// SPDX-License-Identifier: MIT
#include "vey_store.h"
#include "vey_history_match.hpp"
#include <agents-sdk/include/vey/record_keys.hpp>
#include <nlohmann/json.hpp>
#include <sqlite3.h>
#include <algorithm>
#include <cstdint>
#include <chrono>
#include <cstring>
#include <functional>
#include <cstdlib>
#include <limits>
#include <mutex>
#include <memory>
#include <stdexcept>
#include <string>
#include <string_view>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

using J = nlohmann::json;
using i64 = sqlite3_int64;

namespace {
struct Error : std::runtime_error { using std::runtime_error::runtime_error; };
void require(bool v, const char *code) { if (!v) throw Error(code); }
void sql(sqlite3 *db, const char *s) {
    if (sqlite3_exec(db,s,nullptr,nullptr,nullptr)!=SQLITE_OK) throw Error("storage");
}
class Query {
    sqlite3_stmt *stmt = nullptr;
public:
    Query(sqlite3 *db, const std::string &s) {
        if (sqlite3_prepare_v2(db,s.c_str(),-1,&stmt,nullptr)!=SQLITE_OK) throw Error("statement");
    }
    Query(const Query&)=delete;
    ~Query(){ sqlite3_finalize(stmt); }
    std::string_view view(int i) {
        auto p=static_cast<const char *>(sqlite3_column_blob(stmt,i));
        return p ? std::string_view(p,size(i)) : std::string_view();
    }
    void reset(){require(sqlite3_reset(stmt)==SQLITE_OK,"reset");}
    Query &bind(int at,const std::string &s) {
        require(sqlite3_bind_text(stmt,at,s.c_str(),int(s.size()),SQLITE_TRANSIENT)==SQLITE_OK,"bind");
        return *this;
    }
    // Only for immutable data owned by the caller until this statement is
    // finalized. Keep the copying bind for temporaries and reusable queries.
    Query &borrow(int at,const std::string &s) {
        require(sqlite3_bind_text(stmt,at,s.c_str(),int(s.size()),SQLITE_STATIC)==SQLITE_OK,"bind");
        return *this;
    }
    Query &borrow(int,const std::string &&)=delete;
    Query &number(int at,i64 v) {
        require(sqlite3_bind_int64(stmt,at,v)==SQLITE_OK,"bind");
        return *this;
    }
    bool next(){
        int r = sqlite3_step(stmt);
        require(r==SQLITE_ROW||r==SQLITE_DONE,"step");
        return r==SQLITE_ROW;
    }
    std::string string(int i){
        const auto p = reinterpret_cast<const char *>(sqlite3_column_text(stmt,i));
        return p ? std::string(p,sqlite3_column_bytes(stmt,i)) : "";
    }
    // Consume the view before advancing, converting or finalizing the statement.
    std::string_view textView(int i) {
        const auto p=reinterpret_cast<const char *>(sqlite3_column_text(stmt,i));
        return p ? std::string_view(p,sqlite3_column_bytes(stmt,i)) : std::string_view{};
    }
    bool isNull(int i) const { return sqlite3_column_type(stmt,i)==SQLITE_NULL; }
    i64 integer(int i) { return sqlite3_column_int64(stmt,i); }
    int size(int i) { return sqlite3_column_bytes(stmt,i); }
};
struct Transaction {
    sqlite3 *db;
    bool open=true;
    explicit Transaction(sqlite3 *db,bool writing=true):db(db){sql(db,writing?"BEGIN IMMEDIATE":"BEGIN");}
    void commit(){sql(db,"COMMIT");open=false;}
    ~Transaction(){if(open)sqlite3_exec(db,"ROLLBACK",nullptr,nullptr,nullptr);}
};
std::string field(const J &j, const char *key, size_t max, bool required=true) {
    auto s=j.value(key,std::string());
    require((!required||!s.empty())&&s.size()<=max&&s.find('\0')==s.npos,"bad_field");
    return s;
}
std::string kind(const J &j) {
    const auto k=field(j,"kind",20);
    require(k=="thread"||k=="message"||k=="memory"||k=="document"||k=="task"||k=="topic","bad_kind");
    return k;
}
std::string identifier(const J &j,const char *key) {
    std::string v=field(j,key,128);
    for (auto c:v) require((c>='0'&&c<='9')||(c>='A'&&c<='Z')||(c>='a'&&c<='z')||c=='-'||c=='_'||c=='.',"bad_id");
    return v;
}
constexpr i64 maxStamp=32503679999999LL;
i64 stamp(const J &j) {
    require(j.at("stamp").is_number_integer(),"bad_stamp");
    auto v=j.at("stamp").get<i64>();
    require(v>=0 && v<=maxStamp,"bad_stamp");
    return v;
}
J unpack(Query &q) {
    return {{"kind",q.string(0)},{"id",q.string(1)},{"parent",q.string(2)},
            {"stamp",q.integer(3)},{"origin",q.string(4)},{"deleted",bool(q.integer(5))},
            {"data",J::parse(q.string(6))},{"order",q.integer(7)}};
}
enum class WriteMode { replace, merge, create };
bool upsert(sqlite3 *db, const J &r, WriteMode mode) {
    auto type=kind(r), id=identifier(r,"id"), origin=identifier(r,"origin");
    auto parent=field(r,"parent",128,false);
    if(type=="message") identifier(r,"parent");
    bool deleted=r.value("deleted",false);
    auto updated=stamp(r), order=r.value("order",updated);
    require(order>=0 && order<9007199254740992LL,"bad_order");
    static const J tombstone=J::object();
    static const std::string empty;
    const auto &data=deleted ? tombstone : r.at("data");
    require(data.is_object(),"bad_record");
    const auto payload=data.dump();
    require(payload.size()<=2*1024*1024,"record_too_large");
    const auto it=data.find(type=="thread"?"title":"text");
    const auto &text=it==data.end() ? empty : it->get_ref<const std::string&>();
    require(text.size()<=1024*1024&&text.find('\0')==text.npos,"bad_field");
    if(mode==WriteMode::merge && (type=="message"||type=="thread")) {
        Query guard(db,"SELECT parent FROM records WHERE kind=? AND id=?");
        guard.bind(1,type).bind(2,id);
        if(guard.next())require(guard.string(0)==parent,"parent_collision");
    }
    // q is destroyed before payload and the input record, even on errors.
    Query q(db,R"SQL(INSERT INTO records(kind,id,parent,stamp,origin,deleted,payload,sort_key,body)
        VALUES(?,?,?,?,?,?,?,?,?)
        ON CONFLICT(kind,id) DO UPDATE SET parent=excluded.parent,stamp=excluded.stamp,
        origin=excluded.origin,deleted=excluded.deleted,payload=excluded.payload,sort_key=excluded.sort_key,
        body=excluded.body WHERE ?=0 AND (?=0 OR
        (excluded.stamp,excluded.deleted,excluded.origin)>(records.stamp,records.deleted,records.origin)))SQL");
    q.bind(1,type).bind(2,id).bind(3,parent).number(4,updated).bind(5,origin).number(6,deleted)
        .borrow(7,payload).number(8,order).borrow(9,text)
        .number(10,mode==WriteMode::create).number(11,mode==WriteMode::merge).next();
    return sqlite3_changes(db)>0;
}
bool saved_chat(sqlite3 *db, const std::string &id, bool ordinary=false) {
    Query q(db,"SELECT payload FROM records WHERE kind='thread' AND id=? AND deleted=0");
    q.bind(1,id);
    if(!q.next())return false;
    const auto data=J::parse(q.string(0));
    return data.value("id","")==id && data.contains("privateMode") && data.at("privateMode")==false &&
           (!ordinary || !data.value("deviceOnly",false));
}
// Match both the editor's complete view of the note and the prior local
// choice under the same writer lock. Never write back either synced record.
bool set_note_ignored(sqlite3 *db, const J &r) {
    const auto thread=identifier(r,"parent");
    const auto &original=r.at("original");
    const auto note=identifier(original,"id"), scope=original.value("scope","");
    if((!scope.empty() && scope!=thread) || !original.at("updated").is_number_integer()
       || !saved_chat(db,thread))return false;
    {
        Query q(db,"SELECT payload FROM records WHERE kind='memory' AND id=? AND deleted=0");
        q.bind(1,note);
        if(!q.next() || J::parse(q.string(0))!=original)return false;
    }
    Query change(db,r.at("ignored").get<bool>()
        ? "INSERT INTO ignored_notes(thread,note) VALUES(?,?) ON CONFLICT(thread,note) DO NOTHING"
        : "DELETE FROM ignored_notes WHERE thread=? AND note=?");
    change.bind(1,thread).bind(2,note).next();
    return sqlite3_changes(db)==1;
}
// Only a local fork may inherit device choices. Insertion and inheritance
// share a transaction. Continuation batches can only append fresh messages.
void fork_batch(sqlite3 *db, const J &r, const J &rows) {
    const auto child=identifier(r,"id");
    require(!rows.empty(),"bad_batch");
    size_t index=0;
    if(kind(rows.front())=="thread") {
        const auto &row=rows.front(), &data=row.at("data");
        require(identifier(row,"id")==child && identifier(data,"id")==child
                && data.at("privateMode")==false && !row.value("deleted",false),"bad_record");
        require(upsert(db,row,WriteMode::create),"id_collision");
        if(data.contains("parentThread")) {
            const auto parent=identifier(data,"parentThread");
            require(parent!=child && saved_chat(db,parent),"unknown_thread");
            Query copy(db,"INSERT INTO ignored_notes(thread,note) SELECT ?,note FROM ignored_notes WHERE thread=?");
            copy.bind(1,child).bind(2,parent).next();
        }
        ++index;
    } else require(saved_chat(db,child),"unknown_thread");
    for(;index<rows.size();++index) {
        const auto &row=rows[index];
        require(kind(row)=="message" && identifier(row,"parent")==child && !row.value("deleted",false)
                && identifier(row.at("data"),"id")==identifier(row,"id"),"bad_record");
        require(upsert(db,row,WriteMode::create),"id_collision");
    }
}
bool has_note(sqlite3 *db, const std::string &text) {
    Query q(db,"SELECT 1 FROM records WHERE kind='memory' AND deleted=0 AND body=? LIMIT 1");
    q.bind(1,text);
    return q.next();
}
// Compare the entire entry under the SQLite writer lock. A timestamp alone
// cannot distinguish same-millisecond edits or a change to visibility.
bool change_recall(sqlite3 *db, const J &r) {
    const auto type=kind(r), id=identifier(r,"id");
    require(type=="memory" || type=="document","bad_kind");
    const auto &before=r.at("original"), &after=r.at("data");
    require(!before.is_null() || !after.is_null(),"bad_record");
    if(!before.is_null())require(identifier(before,"id")==id,"bad_id");
    if(!after.is_null())require(identifier(after,"id")==id,"bad_id");
    auto time=stamp(r);
    // Distinct app processes can finish extracting the same note. Keep
    // the test and insert together under BEGIN IMMEDIATE. Manual copies
    // are deliberate and may share text with an existing entry.
    if(r.value("automatic",false)) {
        require(type=="memory" && before.is_null() && after.is_object(),"bad_record");
        if(has_note(db,field(after,"text",8192)))return false;
    }
    {
        Query q(db,"SELECT stamp,deleted,payload FROM records WHERE kind=? AND id=?");
        q.bind(1,type).bind(2,id);
        if(q.next()) {
            // A new ID must be unused, including by a tombstone.
            if(before.is_null() || q.integer(1) || J::parse(q.string(2))!=before)return false;
            // A paired device can be ahead of the local wall clock. Advance
            // both revisions so replaying its prior record cannot win.
            require(before.at("updated").is_number_integer(),"bad_stamp");
            const auto prior=before.at("updated").get<i64>();
            if(prior<0 || prior>=maxStamp || q.integer(0)>=maxStamp)return false;
            time=std::max({time,prior+1,q.integer(0)+1});
        } else if(!before.is_null())return false;
    }
    J row={{"kind",type},{"id",id},{"origin",identifier(r,"origin")},{"stamp",time},
           {"deleted",after.is_null()}};
    if(!after.is_null()) {
        row["data"]=after;
        row["data"]["updated"]=time;
    }
    return upsert(db,row,WriteMode::replace);
}
// Date is encoded as seconds since 2001-01-01 by the Apple notebook.
// Read the clock inside the transaction, after any wait for another writer.
bool active_note(const J &data,const std::string &scope) {
    if(!data.is_object() || data.value("scope","")!=scope || !data.value("enabled",false))return false;
    const auto end=data.find("expiresAt");
    if(end==data.end() || end->is_null())return true;
    const auto unixTime=std::chrono::system_clock::now().time_since_epoch();
    return end->is_number() && end->get<double>()>std::chrono::duration<double>(unixTime).count()-978307200.0;
}

bool correct_note_here(sqlite3 *db,const J &r) {
    const auto thread=identifier(r,"parent"), reply=identifier(r,"reply"), id=identifier(r,"id");
    const auto &original=r.at("original");
    const auto note=identifier(original,"id");
    if(note==id || !active_note(original,"") || !original.at("updated").is_number_integer())return false;
    const auto updated=original.at("updated").get<i64>(), time=stamp(r);
    if(updated<0 || updated>maxStamp || !saved_chat(db,thread,true))return false;
    const auto text=field(r,"text",8192), title=field(r,"title",1024,false);
    if(text==original.value("text","") || text.find_first_not_of(" \t\r\n")==text.npos)return false;
    i64 version;
    {
        Query source(db,"SELECT stamp,payload FROM records WHERE kind='memory' AND id=? AND deleted=0");
        source.bind(1,note);
        if(!source.next() || J::parse(source.string(1))!=original)return false;
        version=source.integer(0);
        Query message(db,"SELECT payload FROM records WHERE kind='message' AND parent=? AND id=? AND deleted=0");
        message.bind(1,thread).bind(2,reply);
        if(!message.next())return false;
        const auto saved=J::parse(message.string(0));
        if(saved.value("id","")!=reply || saved.value("role","")!="assistant" ||
            !saved.value("complete",false) || saved.value("importedHistory",false) ||
            saved.value("text","").empty())return false;
        const auto items=saved.find("initialNotes");
        if(items==saved.end() || !items->is_array() || items->size()>64)return false;
        bool found=false;
        for(const auto &item:*items)if(item.value("id","")==note) {
            if(found || !item.at("updated").is_number_integer() || item.at("updated")!=updated)return false;
            found=true;
        }
        if(!found)return false;
    }
    // Supply only reviewed text and title. The new record cannot inherit a
    // pin, hidden tags, source metadata, or a longer lifetime.
    J local={{"id",id},{"scope",thread},{"text",text},{"title",title},{"updated",time},
             {"enabled",true},{"pinned",false},{"tags",J::array()}};
    if(original.contains("expiresAt"))local["expiresAt"]=original.at("expiresAt");
    if(!set_note_ignored(db,{{"parent",thread},{"original",original},{"ignored",true}}))return false;
    if(!change_recall(db,{{"kind","memory"},{"id",id},{"origin",identifier(r,"origin")},{"stamp",time},
                          {"original",nullptr},{"data",local}}))return false;
    Query add(db,"INSERT INTO note_corrections(thread,note,replacement,original_time,original_stamp,local_time,local_stamp) "
                 "VALUES(?,?,?,?,?,?,?)");
    add.bind(1,thread).bind(2,note).bind(3,id).number(4,updated).number(5,version).number(6,time).number(7,time).next();
    return active_note(local,thread);
}

// Resolve at presentation and again under the write lock on confirmation.
// The UI receives no replacement text. A later edit requires separate management.
J note_correction(sqlite3 *db,const J &r,J *replacement=nullptr) {
    const auto thread=identifier(r,"parent");
    const auto &original=r.at("original");
    const auto note=identifier(original,"id");
    Query q(db,R"SQL(SELECT c.replacement,c.original_time,c.local_time,o.payload,l.payload,
            c.stale=0 AND o.stamp=c.original_stamp AND l.stamp=c.local_stamp AND
            NOT EXISTS(SELECT 1 FROM ignored_notes x WHERE x.thread=c.thread AND x.note=c.replacement)
        FROM note_corrections c
        JOIN ignored_notes i ON i.thread=c.thread AND i.note=c.note
        JOIN records o ON o.kind='memory' AND o.id=c.note AND o.deleted=0
        LEFT JOIN records l ON l.kind='memory' AND l.id=c.replacement AND l.deleted=0
        WHERE c.thread=? AND c.note=?)SQL");
    q.bind(1,thread).bind(2,note);
    if(!q.next())return J::object();
    const auto scope=original.value("scope","");
    if((!scope.empty() && scope!=thread) || !saved_chat(db,thread) || J::parse(q.string(3))!=original)
        return J::object();
    const auto id=q.string(0);
    bool restore=q.integer(5) && original.at("updated")==q.integer(1) && active_note(original,"");
    if(restore) {
        auto local=J::parse(q.string(4));
        restore=local.value("id","")==id && local.at("updated")==q.integer(2) && active_note(local,thread);
        if(restore && replacement)*replacement=std::move(local);
    }
    return {{"replacement",id},{"restore",restore}};
}

bool finish_note_correction(sqlite3 *db,const J &r) {
    J local;
    const auto state=note_correction(db,r,&local);
    const auto id=identifier(r,"replacement");
    const bool restore=r.at("restore").get<bool>();
    if(state.empty() || state.at("replacement")!=id || state.at("restore")!=restore)return false;
    const auto thread=identifier(r,"parent");
    const auto &original=r.at("original");
    Query remove(db,"DELETE FROM note_corrections WHERE thread=? AND note=? AND replacement=?");
    remove.bind(1,thread).bind(2,identifier(original,"id")).bind(3,id).next();
    if(sqlite3_changes(db)!=1)return false;
    if(!restore)return true; // Explicit unlink leaves both notes and the exclusion intact.
    auto disabled=local;
    disabled["enabled"]=false;
    if(!change_recall(db,{{"kind","memory"},{"id",id},{"origin",identifier(r,"origin")},{"stamp",stamp(r)},
                          {"original",local},{"data",disabled}}))return false;
    return set_note_ignored(db,{{"parent",thread},{"original",original},{"ignored",false}}) &&
           active_note(original,"") && active_note(local,thread);
}

// The model window is independent of the current UI page. Include the
// specified final user row even when the rest of the page exceeds the budget.
std::string model_window(sqlite3 *db, const J &r) {
    const auto parent=identifier(r,"parent"), last=identifier(r,"id");
    const bool extended=r.value("extended",false);
    // Apple can keep one local evidence notice on a completed message.
    // Preserve the typed row for UI/history comparisons, but charge exactly
    // what the same compact object cost before the display field was added.
    const bool notices=r.value("localPageNotices",false);
    constexpr int noticeBytes=sizeof(R"("searchWithoutPage":true,)")-1;
    constexpr int maxRows=12288;
    // Clamp before narrowing even unusually large JSON numbers to int.
    const auto bounded=[&](const char *key,int fallback,int low,int high) {
        return int(std::clamp(r.value(key,double(fallback)),double(low),double(high)));
    };
    const int budget=bounded("bytes",98304,4096,extended?5*1024*1024:1536*1024);
    const int limit=bounded("limit",512,2,extended?maxRows:1024);
    // Keep the legacy scan bound. Larger windows can skip unfinished rows
    // up to a fixed cap. One lookahead row reports truncation in either case.
    const int scanLimit=extended?maxRows:limit+1;
    Query head(db,"SELECT sort_key FROM records WHERE kind='message' AND parent=? AND id=? AND deleted=0");
    head.bind(1,parent).bind(2,last);
    require(head.next(),"unknown_turn");
    Query q(db,"SELECT id,sort_key,payload FROM records WHERE kind='message' AND parent=? AND deleted=0 "
               "AND (sort_key,id)<=(?,?) ORDER BY sort_key DESC,id DESC LIMIT ?");
    q.bind(1,parent).number(2,head.integer(0)).bind(3,last).number(4,scanLimit+1);
    struct Row { std::string data,quotedID; i64 order; };
    std::vector<Row> page;
    bool more=false;
    int used=0,scanned=0;
    size_t capacity=64;
    while (q.next()) {
        int length=q.size(2);
        if (!page.empty() && (length>budget-used+(notices?noticeBytes:0) || int(page.size())==limit || scanned==scanLimit)) {
            more=true;
            break;
        }
        // upsert stores compact JSON. Validate the payload and keep only
        // the top-level fields needed here. Reuse the raw bytes in the reply.
        const auto raw=q.view(2);
        const auto body=J::parse(raw,[notices](int depth,J::parse_event_t event,J &key) {
            return event!=J::parse_event_t::key ||
                (depth==1 && (key=="complete" || key=="id" || (notices && key=="searchWithoutPage")));
        });
        const bool complete=body.value("complete",true);
        if (notices && complete && body.contains("id")) {
            auto flag=body.find("searchWithoutPage");
            if (flag!=body.end() && flag->is_boolean() && flag->get<bool>()) length-=noticeBytes;
        }
        if (!page.empty() && length>budget-used) { more=true; break; }
        ++scanned;
        used+=length;
        const auto id=q.string(0);
        if(page.empty())require(complete && id==last,"unknown_turn");
        if(!complete)continue;
        const auto embedded=field(body,"id",128,false);
        require(embedded.empty() || embedded==id,"bad_id");
        page.push_back({std::string(raw),J(id).dump(),q.integer(1)});
        capacity+=raw.size()+page.back().quotedID.size()+48; // wrapper, order and comma
    }
    require(!page.empty(),"unknown_turn");
    std::string reply;
    reply.reserve(capacity);
    reply+="{\"bytes\":"+std::to_string(used)+",\"more\":";
    reply+=(more?"true":"false");
    reply+=",\"ok\":true,\"records\":[";
    for(auto it=page.rbegin();it!=page.rend();++it) {
        if(it!=page.rbegin())reply+=',';
        reply+="{\"data\":";
        reply+=it->data;
        reply+=",\"id\":";
        reply+=it->quotedID;
        reply+=",\"order\":"+std::to_string(it->order)+"}";
    }
    reply+="]}";
    return reply;
}
std::string fold(std::string x) {
    for(char &c:x) if(c>='A'&&c<='Z') c=char(c+('a'-'A'));
    return x;
}
vey::record_keys::Keys required_keys(const std::vector<std::string> &terms) {
    vey::record_keys::Keys keys;
    for(const auto &t:terms) if(vey::record_keys::identifier(t)) keys.insert(t);
    return keys;
}
size_t first_chars(std::string_view text, size_t count) {
    size_t end=0;
    while(end<text.size()){
        if((static_cast<unsigned char>(text[end])&0xc0)!=0x80){
            if(!count)break;
            --count;
        }
        ++end;
    }
    return end;
}
// The host budgets excerpts in bytes. Preserve enough lead-in for context
// and put the matching fragment near the front without splitting a scalar.
std::string around_match(std::string_view text, size_t offset) {
    auto start = text.size() > 224 && offset > 96 ? offset - 96 : 0;
    while(start && (static_cast<unsigned char>(text[start]) & 0xc0) == 0x80) --start;
    auto end=start+first_chars(text.substr(start),1400);
    return (start ? "…" : "") + std::string(text.substr(start,end-start)) + (end < text.size() ? "…" : "");
}
// Only earlier, non-deleted user text in one conversation is eligible. The
// SDK ranks this shortlist in the host. No generated answer, attachment or
// cross-chat note is selected here. Avoid materializing the whole transcript.
J shortlist(sqlite3 *db,const J &r){
    const auto parent=identifier(r,"parent");
    const auto before=r.at("before").get<i64>();
    require(before>0 && before<9007199254740992LL,"bad_order");
    const auto &input=r.at("terms");
    require(input.is_array() && input.size()<=24,"term_count");
    std::vector<std::string> terms;
    std::unordered_set<std::string> seen;
    for(const auto &element:input){
        require(element.is_string(),"term_type");
        auto token=fold(element.get<std::string>());
        if(token.size()<2 ||token.size()>96 ||token.find('\0')!=token.npos)continue;
        if(seen.insert(token).second)terms.push_back(std::move(token));
    }
    struct Hit{int score;i64 date;std::string id,text;};
    const auto keys = required_keys(terms);
    std::vector<Hit> best;
    int rows=0,bytes=0,total=0,extended=0,clamped=0;
    bool limited=false;
    constexpr int budget=4*1024*1024;
    if(!terms.empty()){
        Query q(db,"SELECT id,sort_key,substr(CAST(body AS BLOB),1,16385),payload FROM records "
                   "WHERE kind='message' AND parent=? AND deleted=0 AND sort_key<? ORDER BY sort_key DESC,id DESC LIMIT 8193");
        q.bind(1,parent).number(2,before);
        while(q.next()){
            if(rows>=8192 || bytes>=budget){limited=true;break;}
            ++rows;
            const auto raw=q.view(2);
            if(raw.empty())continue;
            size_t end=raw.size();
            if(end>1400){
                const size_t prefix=first_chars(raw,1400);
                if(prefix<end){
                    // Only count on demand. Reserve room for all remaining
                    // legacy prefixes before looking deeper into any record.
                    if(total==0){
                        // Use the covering timeline index. Counting tombstones
                        // as well makes this a conservative upper bound.
                        Query count(db,"SELECT COUNT(*) FROM (SELECT 1 FROM records WHERE kind='message' "
                                       "AND parent=? AND sort_key<? LIMIT 8192)");
                        count.bind(1,parent).number(2,before);
                        require(count.next(),"row_count");
                        total=int(count.integer(0));
                    }
                    const int share=(budget-bytes)/std::max(1,total-rows+1);
                    end=share>=1400*4 ? std::min(end,size_t(std::min(16384,share))) : prefix;
                    if(end<raw.size()){
                        ++clamped;
                        while(end && (static_cast<unsigned char>(raw[end])&0xc0)==0x80)--end;
                    }
                    if(end>prefix)++extended;
                }
            }
            if(int(end)>budget-bytes){limited=true;break;}
            bytes+=int(end);
            auto text=fold(std::string(raw.substr(0,end)));
            auto offset=vey::record_keys::locate(text,keys,end<raw.size());
            if(!keys.empty() && offset==text.npos)continue;
            int n=0;
            size_t longest=0;
            for(const auto &t:terms){
                auto pos=text.find(t);
                if(pos==text.npos)continue;
                ++n;
                if(keys.empty() && t.size()>longest){offset=pos;longest=t.size();}
            }
            if(n==0 || (best.size()==32 && n<=best.back().score))continue;
            const auto body=J::parse(q.string(3));
            if(body.value("role","")!="user" ||!body.value("complete",true))continue;
            const auto pos=std::find_if(best.begin(),best.end(),[&](const Hit& h){return n>h.score;});
            best.insert(pos,{n,q.integer(1),q.string(0),around_match(raw.substr(0,end),offset)});
            if(best.size()>32)best.pop_back();
        }
    }
    J result=J::array();
    for (const auto &h:best) result.push_back({{"id",h.id},{"text",h.text},{"updated",h.date}});
    return {{"ok",true},{"records",std::move(result)},{"scanned",rows},{"limited",limited||clamped>0},
            {"read_bytes",bytes},{"extended",extended},{"clamped",clamped}};
}
// The SDK sends its short list of terms, including fragments of keys. A tag
// containing only one of those fragments is not a match for the full key.
std::vector<std::string_view> label_terms(const std::vector<std::string> &terms,
                                          const vey::record_keys::Keys &keys) {
    std::vector<std::string_view> words(terms.begin(),terms.end());
    for(std::string_view key:keys) {
        words.erase(std::remove(words.begin(),words.end(),key),words.end());
        while(!key.empty()) {
            const auto end=key.find_first_of("-_");
            const auto part=key.substr(0,end);
            words.erase(std::remove(words.begin(),words.end(),part),words.end());
            if(end==key.npos)break;
            key.remove_prefix(end+1);
        }
    }
    return words;
}

bool matching_label(std::string_view value,size_t limit,const vey::record_keys::Keys &keys,
                    const std::vector<std::string_view> &words) {
    const auto text=value.substr(0,limit);
    if(vey::record_keys::locate(text,keys,text.size()<value.size())!=text.npos)return true;
    for(const auto word:words) {
        for(auto i=text.find(word);i!=text.npos;i=text.find(word,i+1)) {
            // The topic operation already split CJK words into bigrams.
            if(static_cast<unsigned char>(word.front())>=0xe0)return true;
            if(i && vey::record_keys::part(text[i-1]))continue;
            const auto end=i+word.size();
            if(end==value.size() || !vey::record_keys::part(value[end]))return true;
        }
    }
    return false;
}

struct Hit {
    int score, row;
    std::string id;
    bool before(const Hit &other) const {
        return score!=other.score ? score>other.score : row<other.row;
    }
};

void retain_hit(std::vector<Hit> &best,size_t cap,Hit item) {
    if(best.size()==cap && !item.before(best.back()))return;
    const auto pos=std::find_if(best.begin(),best.end(),[&](const Hit &h){return item.before(h);});
    best.insert(pos,std::move(item));
    if(best.size()>cap)best.pop_back();
}

// At most 8192 scan positions. A pin plus 24 body and label hits scores 200.
// No text or ID from a discarded row is retained on the ordinary path.
struct NoteRank {
    size_t hash;
    uint16_t row;
    uint8_t score;
    std::pair<bool,bool> priority;
    bool repeated=false;
};

bool mark_competing_copies(std::vector<NoteRank> &notes,const Hit &last) {
    std::sort(notes.begin(),notes.end(),[](const auto &a,const auto &b){return a.hash<b.hash;});
    bool compete=false;
    for(size_t i=1;i<notes.size();++i) {
        if(notes[i].hash!=notes[i-1].hash)continue;
        for(auto *n:{&notes[i-1],&notes[i]}) {
            n->repeated=true;
            if(n->score>last.score || (n->score==last.score && n->row<=last.row))compete=true;
        }
    }
    if(compete)std::sort(notes.begin(),notes.end(),[](const auto &a,const auto &b){return a.row<b.row;});
    return compete;
}

// A late source can displace a copy even when its coarse score is lower.
// Revisit only the admitted scan positions in the same SQLite snapshot.
// Reuse their eligibility and scores without a second parse of the payloads.
void select_distinct_notes(sqlite3 *db,const std::string &selection,const std::string &scope,
               const std::vector<NoteRank> &notes,size_t cap,std::vector<Hit> &best) {
    struct Group {
        Hit winner;
        std::pair<bool,bool> priority;
        int sample=-1;
    };
    // A hash only identifies possible copies. Check exact, case-sensitive
    // bytes and cache at most 96 confirmed notebook-sized repeats.
    std::unordered_multimap<size_t,Group> groups;
    std::vector<std::string> samples;
    std::vector<Hit> copies;
    Query original(db,"SELECT body FROM records WHERE kind='memory' AND id=?");
    Query read(db,"SELECT id,body "+selection);
    read.bind(1,"memory").bind(2,scope);
    best.clear();
    int row=0;
    for(const auto &rank:notes) {
        while(row<rank.row) {require(read.next(),"storage");++row;}
        if(!rank.repeated) {
            if(best.size()<cap || rank.score>best.back().score)
                retain_hit(best,cap,{rank.score,row,read.string(0)});
            continue;
        }
        Hit item{rank.score,row,read.string(0)};
        auto [it,end]=groups.equal_range(rank.hash);
        for(;it!=end;++it) {
            auto &group=it->second;
            const auto body=read.view(1);
            if(group.sample>=0) {
                if(samples[group.sample]!=body)continue;
            } else {
                original.reset();
                original.bind(1,group.winner.id);
                if(!original.next() || original.view(0)!=body)continue;
                if(samples.size()<cap && body.size()<=8192) {
                    group.sample=int(samples.size());
                    samples.emplace_back(body);
                }
            }
            if(rank.priority>group.priority || (rank.priority==group.priority && item.id<group.winner.id)) {
                group.priority=rank.priority;
                std::swap(item,group.winner);
            }
            retain_hit(copies,cap,std::move(item));
            break;
        }
        if(it==end)groups.emplace(rank.hash,Group{std::move(item),rank.priority});
    }
    for(auto &entry:groups)retain_hit(best,cap,std::move(entry.second.winner));
    for(auto &item:copies) {
        if(best.size()==cap)break;
        best.push_back(std::move(item));
    }
}

// Select candidates before the Swift bridge builds a model request. Keep a
// bounded, best-first list of IDs. The UI page and the model input are separate.
// The host uses Foundation's reference date for Codable Date values.
J recall_candidates(sqlite3 *db, const J &r) {
    const auto type = kind(r);
    require(type == "memory" || type == "document", "bad_kind");
    const auto scope = identifier(r, "parent");
    const auto now = r.at("reference_seconds").get<double>();
    require(now > 0 && now < 32503680000.0, "bad_time");
    const auto &input = r.at("terms");
    require(input.is_array() && input.size() <= 24, "term_count");
    std::vector<std::string> terms;
    for (const auto &element : input) {
        require(element.is_string(), "term_type");
        auto term = fold(element.get<std::string>());
        if (term.size() < 2 || term.size() > 96 || term.find('\0') != term.npos) continue;
        if (std::find(terms.begin(), terms.end(), term) == terms.end()) terms.push_back(std::move(term));
    }
    const bool memory = type == "memory";
    const size_t cap = memory ? 96 : 16;
    const auto keys = required_keys(terms);
    constexpr int max_read = 16 * 1024 * 1024;
    constexpr int max_output = 1536 * 1024;
    const auto words = memory ? label_terms(terms,keys) : std::vector<std::string_view>{};
    std::vector<NoteRank> pool;
    int matchedBytes=0;
    std::vector<Hit> best;
    best.reserve(cap + 1);
    // A skipped pin must not consume a scan slot, a shortlist slot or the
    // tool eligibility count. Document IDs live in a separate namespace.
    std::string command="FROM records WHERE kind=? AND deleted=0 ";
    if(memory)command+="AND id NOT IN (SELECT note FROM ignored_notes WHERE thread=?) ";
    command+="ORDER BY sort_key DESC,id DESC LIMIT 8193";
    Query scan(db,"SELECT id,payload "+command);
    scan.bind(1, type);
    if(memory)scan.bind(2,scope);
    bool limited = false;
    int scanned = 0, bytes = 0, eligible = 0;
    while (scan.next()) {
        const int length = scan.size(1);
        if (scanned == 8192 || length > max_read - bytes) { limited = true; break; }
        ++scanned;
        bytes += length;
        auto row = J::parse(scan.string(1));
        if (!row.value("enabled", true)) continue;
        const auto owner = row.value("scope", "");
        if (!owner.empty() && owner != scope) continue;
        if (row.contains("expiresAt") && !row["expiresAt"].is_null()) {
            if (!row["expiresAt"].is_number() || row["expiresAt"].get<double>() <= now) continue;
        }
        const auto id = scan.string(0);
        if (row.value("id", "") != id) continue;
        ++eligible;
        const auto text = fold(row.value("text", ""));
        auto labels = fold(row.value("title", ""));
        bool match=memory && !keys.empty() && matching_label(labels,1024,keys,{});
        if (row.contains("tags") && row["tags"].is_array()) {
            size_t checked=0;
            for (const auto &tag : row["tags"]) {
                const bool compare=memory && !match && checked++<64;
                if (labels.size()>4096 && !compare)break;
                if (!tag.is_string())continue;
                const auto label=fold(tag.get<std::string>());
                if(compare)match=matching_label(label,256,keys,words);
                if(labels.size()<=4096)labels += " " + label;
            }
        }
        // The agent SDK applies its own scope, term frequency and precision
        // policy next. A pin applies to memories only, never to unrelated files.
        const bool pinned=memory && row.value("pinned", false);
        int score = pinned ? 128 : 0;
        if(!score && !keys.empty() && vey::record_keys::locate(text,keys)==text.npos
            && vey::record_keys::locate(labels,keys)==labels.npos) continue;
        for (const auto &term : terms) {
            if (text.find(term) != text.npos) score += 2;
            if (labels.find(term) != labels.npos) ++score;
        }
        if (!score || (memory && text.empty())) continue;
        if(memory) {
            const auto &body=row.at("text").get_ref<const std::string &>();
            pool.push_back({std::hash<std::string_view>{}(body),uint16_t(scanned),uint8_t(score),{pinned,match}});
            matchedBytes+=length;
        }
        if(best.size()<cap || score>best.back().score)retain_hit(best,cap,{score,scanned,id});
    }
    // Documents keep separate citation identities even with identical text.
    // Keep all note sources for SDK ranking while the normal pool fits.
    if(memory && (pool.size()>cap || matchedBytes>max_output) && mark_competing_copies(pool,best.back()))
        select_distinct_notes(db,command,scope,pool,cap,best);
    // limited reports scan or byte truncation, independent of the normal
    // candidate count cap. The SDK still owns the final model budget.
    J records = J::array();
    int size = 0;
    for (const auto &hit : best) {
        Query load(db, "SELECT payload FROM records WHERE kind=? AND id=? AND deleted=0");
        load.bind(1, type).bind(2, hit.id);
        if (!load.next()) continue;
        const int length = load.size(0);
        if (length > max_output - size) { limited = true; continue; }
        size += length;
        records.push_back(J::parse(load.string(0)));
    }
    return {{"ok",true},{"records",std::move(records)},{"scanned",scanned},{"limited",limited},
            {"eligible",eligible},{"bytes",size}};
}
// Search the message body only. A full saved message can include an
// attachment, receipts and usage data that have no place in the library.
J message_hits(sqlite3 *db,const J& r) {
    const bool starred=r.value("starred",false);
    const auto query=field(r,"query",1024,!starred);
    const vey::history::Phrase phrase(query);
    const size_t limit=std::clamp(r.value("limit",60),1,60);
    std::string select="SELECT id,parent,sort_key,";
    select+=starred?"length(CAST(payload AS BLOB)),CASE WHEN json_type(payload,'$.starred')='true' THEN body END":"0,body";
    select+=" FROM records WHERE kind='message' AND deleted=0";
    if(r.contains("before"))select+=" AND (sort_key,id)<(?1,?2)";
    select+=" ORDER BY sort_key DESC,id DESC";
    Query page(db,select);
    if(r.contains("before")) {
        const auto &previous=r.at("before");
        const auto &order=previous.at("order");
        require(order.is_number_integer()&&order>=0&&order<9007199254740992LL,"bad_order");
        page.number(1,order.get<i64>()).bind(2,identifier(previous,"id"));
    }
    J items=J::array();
    std::unordered_map<std::string,std::string> titles;
    std::string last;
    i64 order=0;
    size_t visited=0,bytes=0,returned=0;
    bool more=false;
    // Return control to the host regularly so a changed query can retire a
    // scan and the store can serve a new message between pages.
    while(page.next()) {
        if(items.size()>=limit||visited>=512||bytes>=4*1024*1024||returned>=1024*1024) {
            more=true;
            break;
        }
        ++visited;
        last=page.string(0);
        order=page.integer(2);
        if(starred)bytes+=size_t(page.integer(3));
        if(page.isNull(4))continue;
        const auto text=page.textView(4);
        if(!starred)bytes+=text.size();
        const auto pos=starred?size_t(0):phrase.find(text,[]{});
        if(pos==text.npos)continue;
        const auto parent=page.string(1);
        if(!titles.count(parent)) {
            Query owner(db,"SELECT substr(body,1,160) FROM records WHERE kind='thread' AND id=?1 AND deleted=0 "
                           "AND json_type(payload,'$.privateMode')='false' AND json_extract(payload,'$.id')=id");
            owner.bind(1,parent);
            if(!owner.next())continue;
            titles.emplace(parent,owner.string(0));
        }
        J hit={{"id",last},{"parent",parent},{"title",titles.at(parent)}};
        if(starred&&!query.empty()) {
            // Retain the existing locale-aware Foundation search for
            // favorites. Pass only a starred body, never its other fields.
            hit["starredText"]=std::string(text);
            returned+=text.size();
        } else {
            const auto end=pos+(starred?0:phrase.size());
            size_t first=pos;
            for(size_t n=0;n<20&&first;++n) {
                --first;
                while(first&&(static_cast<unsigned char>(text[first])&0xc0)==0x80)--first;
            }
            const auto tail=end+first_chars(text.substr(end),starred?210:140);
            hit["prefix"]=(first?"…":"")+std::string(text.substr(first,pos-first));
            hit["match"]=std::string(text.substr(pos,end-pos));
            hit["suffix"]=std::string(text.substr(end,tail-end))+(tail<text.size()?"…":"");
        }
        items.push_back(std::move(hit));
    }
    J result={{"ok",true},{"records",std::move(items)},{"more",more}};
    if(more)result["before"]={{"id",last},{"order",order}};
    return result;
}

// Read-only library inspection. The ordinary conversation always opens at
// its real newest page. A distant match never becomes a partial timeline.
J inspect_message(sqlite3 *db,const J &r) {
    const auto thread=identifier(r,"parent"),id=identifier(r,"id");
    const bool starred=r.value("starred",false);
    const auto match=field(r,"match",4096,!starred);
    Query owner(db,"SELECT substr(body,1,160) FROM records WHERE kind='thread' AND id=? AND deleted=0 "
                   "AND json_type(payload,'$.privateMode')='false' AND json_extract(payload,'$.id')=id");
    owner.bind(1,thread);
    require(owner.next(),"unknown_turn");
    // Prefer the exact saved match. This also covers a starred result
    // matched with Foundation's locale-aware comparison on the device.
    const std::string fields=
        "SELECT id,sort_key,body,json_extract(payload,'$.role'),json_type(payload,'$.complete')='true',"
        "json_type(payload,'$.searchWithoutPage')='true' AND json_type(payload,'$.importedHistory') IS NOT 'true' "
        "AND json_extract(payload,'$.imageLocal') IS NULL AND json_extract(payload,'$.reference') IS NULL "
        "AND json_extract(payload,'$.contentType') IS NULL AND json_extract(payload,'$.filename') IS NULL "
        "AND json_extract(payload,'$.attachmentExcerpt') IS NULL AND COALESCE(json_array_length(payload,'$.initialNotes'),0)=0,"
        "json_type(payload,'$.starred')='true',json_extract(payload,'$.id')=id "
        "FROM records WHERE kind='message' AND parent=?1 AND deleted=0 ";
    Query center(db,fields+"AND id=?2");
    center.bind(1,thread).bind(2,id);
    require(center.next()&&center.integer(7)&&(!starred||center.integer(6)),"unknown_turn");
    const i64 order=center.integer(1);
    const auto text=center.textView(2);
    const auto pos=match.empty()?0:vey::history::Phrase(match).find(text,[]{});
    require(pos!=text.npos && text.substr(pos,match.size())==match,"unknown_turn");
    // Mirror the first timeline page, including its byte limit. Only IDs
    // and byte counts cross this bounded cursor. No intervening decoder.
    Query recent(db,"SELECT id,length(CAST(payload AS BLOB)) FROM records WHERE kind='message' "
                    "AND parent=? AND deleted=0 ORDER BY sort_key DESC,id DESC LIMIT 80");
    recent.bind(1,thread);
    size_t bytes=0;
    while(recent.next()) {
        bytes+=size_t(recent.integer(1));
        if(bytes>5*1024*1024)break;
        if(recent.string(0)==id)return {{"ok",true},{"recent",true}};
    }
    auto rows=J::array();
    auto append=[&](Query &q,int side) {
        require(q.integer(7),"bad_id");
        const auto body=q.textView(2);
        size_t start=side<0?body.size():side>0?0:pos;
        const size_t before=side<0?240:side>0?0:180;
        for(size_t n=0;n<before&&start;++n) {
            --start;
            while(start&&(static_cast<unsigned char>(body[start])&0xc0)==0x80)--start;
        }
        const size_t boundary=side<0?body.size():side>0?0:pos;
        const size_t end=boundary+(side==0?match.size():0);
        const size_t tail=end+first_chars(body.substr(end),side==0?560:240);
        const auto role=q.textView(3);
        rows.push_back({{"id",q.string(0)},{"order",q.integer(1)},
            {"role",role=="assistant"?"assistant":role=="user"?"user":"other"},
            {"complete",bool(q.integer(4))},{"notice",role=="assistant"&&!body.empty()&&q.integer(4)&&q.integer(5)},
            {"prefix",(start?"…":"")+std::string(body.substr(start,boundary-start))},
            {"match",side==0?match:""},{"suffix",std::string(body.substr(end,tail-end))+(tail<body.size()?"…":"")}});
    };
    auto adjacent=[&](int side) {
        const auto clause=side<0?"AND (sort_key,id)<(?2,?3) ORDER BY sort_key DESC,id DESC LIMIT 1"
                                :"AND (sort_key,id)>(?2,?3) ORDER BY sort_key,id LIMIT 1";
        Query row(db,fields+clause);
        row.bind(1,thread).number(2,order).bind(3,id);
        if(row.next())append(row,side);
    };
    adjacent(-1);
    append(center,0);
    adjacent(1);
    return {{"ok",true},{"title",owner.string(0)},{"records",std::move(rows)}};
}

J operate(sqlite3 *db,const J&r,const std::string &op){
    J result={{"ok",true}};
    if(op=="message_hits")return message_hits(db,r);
    if(op=="inspect_message") {
        Transaction read(db,false);
        auto result=inspect_message(db,r);
        read.commit();
        return result;
    }
    if(op=="earlier")return shortlist(db,r);
    if(op=="recall") {
        // The bounded scan and the payload reads need the same snapshot.
        Transaction read(db,false);
        auto reply=recall_candidates(db,r);
        read.commit();
        return reply;
    }
    if(op=="ignored_notes") {
        const bool include=r.value("includeCorrections",false);
        Query q(db,include ?
            "SELECT i.note, c.replacement FROM ignored_notes i LEFT JOIN note_corrections c "
            "ON c.thread=i.thread AND c.note=i.note WHERE i.thread=?" :
            "SELECT note FROM ignored_notes WHERE thread=?");
        q.bind(1,identifier(r,"parent"));
        auto ids=J::array(), links=J::array(), originals=J::object();
        while(q.next()) {
            ids.push_back(q.string(0));
            if(include && q.size(1)>0) {
                links.push_back(q.string(0));
                originals[q.string(1)]=q.string(0);
            }
        }
        result["ids"]=std::move(ids);
        if(include) {
            result["corrections"]=std::move(links);
            result["originals"]=std::move(originals);
        }
    } else if(op=="note_correction") {
        Transaction tx(db,false);
        result.update(note_correction(db,r));
        tx.commit();
    } else if(op=="correct_note_here" || op=="finish_note_correction") {
        Transaction tx(db);
        const bool changed=op=="correct_note_here" ? correct_note_here(db,r) : finish_note_correction(db,r);
        result["changed"]=changed;
        if(changed)tx.commit(); // All earlier writes roll back on a failed comparison.
    } else if(op=="set_note_ignored") {
        Transaction tx(db);
        result["changed"]=set_note_ignored(db,r);
        tx.commit();
    } else if(op=="change_recall") {
        Transaction tx(db);
        result["changed"]=change_recall(db,r);
        tx.commit();
    } else if(op=="write"||op=="merge"||op=="fork") {
        const auto &rows=r.at("records");
        require(rows.is_array()&&rows.size()<=1024,"bad_batch");
        Transaction tx(db);
        size_t changed=0;
        if(op=="fork") {
            fork_batch(db,r,rows);
            changed=rows.size();
        } else {
            const auto mode=op=="merge" ? WriteMode::merge : WriteMode::replace;
            for(const auto &row:rows)changed+=upsert(db,row,mode);
        }
        tx.commit();
        result["changed"]=changed;
    } else if(op=="delete"){
        const auto type=kind(r), id=identifier(r,"id"), origin=identifier(r,"origin");
        auto t=stamp(r);
        Transaction tx(db);
        // Purge the content, retain a tombstone for paired devices.
        Query q(db,"UPDATE records SET payload='{}',body='',deleted=1,stamp=?,origin=? "
                   "WHERE (kind=? AND id=?) OR (?='thread' AND kind='message' AND parent=?)");
        q.number(1,t).bind(2,origin).bind(3,type).bind(4,id).bind(5,type).bind(6,id).next();
        result["changed"]=sqlite3_changes(db);
        tx.commit();
    } else if(op=="list" || op=="search"){
        const auto type=kind(r);
        const auto limit=std::clamp(r.value("limit",80),1,1024);
        const int offset=std::clamp(r.value("offset",0),0,10000000);
        auto parent=field(r,"parent",128,false);
        auto filter=field(r,"query",1024,false);
        auto id=field(r,"id",128,false);
        bool includeDeleted=r.value("deleted",false);
        std::string command = "SELECT kind,id,parent,stamp,origin,deleted,payload,sort_key FROM records WHERE kind=?1";
        if(!includeDeleted) command+=" AND deleted=0";
        if(!parent.empty())command+=" AND parent=?2";
        if(type=="document" || type=="memory"){
            if(!filter.empty())command+=" AND (instr(lower(body),lower(?3))>0 OR "
                "instr(lower(json_extract(payload,'$.title')),lower(?3))>0 OR "
                "EXISTS(SELECT 1 FROM json_each(payload,'$.tags') WHERE instr(lower(value),lower(?3))>0))";
            if(r.value("unscoped",false))command+=" AND COALESCE(json_extract(payload,'$.scope'),'')=''";
        } else if(!filter.empty())command+=" AND instr(lower(body),lower(?3))>0";
        if(!id.empty())command+=" AND id=?4";
        // Order by insertion time within the conversation and by recent activity elsewhere.
        command+=r.value("ascending",false) ? " ORDER BY sort_key,id" : " ORDER BY sort_key DESC,id DESC";
        command+=" LIMIT ?5 OFFSET ?6";
        Query q(db,command);
        q.bind(1,type).number(5,limit+1).number(6,offset);
        if(!parent.empty())q.bind(2,parent);
        if(!filter.empty())q.bind(3,filter);
        if(!id.empty())q.bind(4,id);
        J records=J::array();
        size_t bytes=0;
        bool more=false;
        while(q.next()){
            size_t len=q.string(6).size();
            if(int(records.size())>=limit||(!records.empty()&&bytes+len>5*1024*1024)){more=true;break;}
            bytes+=len;
            records.push_back(unpack(q));
        }
        result["records"]=std::move(records);
        result["more"]=more;
    } else if(op=="claim"){
        // INSERT OR IGNORE gives at most one dispatch per response and tool ID, even across restarts.
        auto call=field(r,"id",512);
        Query q(db,"INSERT OR IGNORE INTO ledger (id,stamp) VALUES(?,?)");
        q.bind(1,call).number(2,stamp(r)).next();
        result["granted"]=sqlite3_changes(db)>0;
    } else if(op=="notebook_counts"){
        Query q(db,"SELECT kind,COUNT(*) FROM records WHERE kind IN ('memory','document') AND deleted=0 GROUP BY kind");
        while(q.next())result[q.string(0)]=q.integer(1);
    } else if(op=="has_note"){
        result["present"]=has_note(db,field(r,"text",8192));
    } else if(op=="stats"){
        Query q(db,"SELECT kind,COUNT(*),COALESCE(SUM(length(CAST(payload AS BLOB))),0) FROM records WHERE deleted=0 GROUP BY kind");
        result["counts"]=J::object();
        result["bytes"]=0;
        i64 bytes=0;
        while(q.next()){result["counts"][q.string(0)]=q.integer(1);bytes+=q.integer(2);}
        result["bytes"]=bytes;
    } else if(op=="prune"){
        Query q(db,"DELETE FROM ledger WHERE stamp < ?");q.number(1,stamp(r)).next();
        result["pruned"]=sqlite3_changes(db);
    } else if(op=="flush"){
        sql(db,"PRAGMA wal_checkpoint(TRUNCATE)");
    } else throw Error("bad_operation");
    return result;
}
}
struct vey_store {
    sqlite3 *db=nullptr;
    std::mutex lock;
    ~vey_store(){if(db)sqlite3_close_v2(db);}
};
extern "C" vey_store *vey_store_open(const char *path) {
    if(!path||!*path)return nullptr;
    try {
        auto s=std::make_unique<vey_store>();
        require(sqlite3_open_v2(path,&s->db,SQLITE_OPEN_READWRITE|SQLITE_OPEN_CREATE|SQLITE_OPEN_FULLMUTEX,nullptr)==SQLITE_OK,"open");
        sqlite3_busy_timeout(s->db,3000);
        sql(s->db,"PRAGMA journal_mode=WAL; PRAGMA secure_delete=ON; PRAGMA synchronous=NORMAL; PRAGMA trusted_schema=OFF; PRAGMA cache_size=-2048");
        Query version(s->db,"PRAGMA user_version");
        require(version.next() && version.integer(0)<=1,"unsupported_schema");
        sql(s->db,R"SQL(CREATE TABLE IF NOT EXISTS records(
            kind TEXT NOT NULL, id TEXT NOT NULL, parent TEXT NOT NULL, stamp INTEGER NOT NULL,
            origin TEXT NOT NULL, deleted INTEGER NOT NULL, payload TEXT NOT NULL,
            sort_key INTEGER NOT NULL, body TEXT NOT NULL, PRIMARY KEY(kind,id)) WITHOUT ROWID;
            CREATE INDEX IF NOT EXISTS timeline ON records(kind,parent,sort_key,id);
            CREATE INDEX IF NOT EXISTS recent ON records(kind,sort_key,id);
            CREATE TABLE IF NOT EXISTS ledger(id TEXT PRIMARY KEY, stamp INTEGER NOT NULL) WITHOUT ROWID;
            CREATE INDEX IF NOT EXISTS ledger_dates ON ledger(stamp);
            CREATE TABLE IF NOT EXISTS ignored_notes(
                thread TEXT NOT NULL, note TEXT NOT NULL, PRIMARY KEY(thread,note)) WITHOUT ROWID;
            CREATE INDEX IF NOT EXISTS ignored_by_note ON ignored_notes(note);
            CREATE TABLE IF NOT EXISTS note_corrections(
                thread TEXT NOT NULL, note TEXT NOT NULL, replacement TEXT NOT NULL UNIQUE,
                original_time INTEGER NOT NULL, original_stamp INTEGER NOT NULL,
                local_time INTEGER NOT NULL, local_stamp INTEGER NOT NULL, stale INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY(thread,note)) WITHOUT ROWID;
            CREATE INDEX IF NOT EXISTS corrections_by_note ON note_corrections(note);
            CREATE TRIGGER IF NOT EXISTS invalidate_note_correction AFTER UPDATE ON records
                WHEN NEW.kind='memory' AND (OLD.payload!=NEW.payload OR OLD.deleted!=NEW.deleted
                    OR OLD.stamp!=NEW.stamp OR OLD.origin!=NEW.origin)
                BEGIN UPDATE note_corrections SET stale=1 WHERE note=NEW.id OR replacement=NEW.id; END;
            -- Older clients only know the generic unmute operation. A confirmed
            -- restore drops the link first. Deleting the chat or note still cleans up.
            CREATE TRIGGER IF NOT EXISTS protect_note_correction BEFORE DELETE ON ignored_notes
                WHEN EXISTS(SELECT 1 FROM note_corrections c
                    JOIN records t ON t.kind='thread' AND t.id=c.thread AND t.deleted=0
                    JOIN records n ON n.kind='memory' AND n.id=c.note AND n.deleted=0
                    WHERE c.thread=OLD.thread AND c.note=OLD.note)
                BEGIN SELECT RAISE(IGNORE); END;
            CREATE TRIGGER IF NOT EXISTS forget_note_correction AFTER DELETE ON ignored_notes
                BEGIN DELETE FROM note_corrections WHERE thread=OLD.thread AND note=OLD.note; END;
            CREATE TRIGGER IF NOT EXISTS forget_thread_notes AFTER UPDATE OF deleted ON records
                WHEN NEW.deleted=1 AND NEW.kind='thread'
                BEGIN DELETE FROM ignored_notes WHERE thread=NEW.id; END;
            CREATE TRIGGER IF NOT EXISTS forget_note_threads AFTER UPDATE OF deleted ON records
                WHEN NEW.deleted=1 AND NEW.kind='memory'
                BEGIN DELETE FROM ignored_notes WHERE note=NEW.id; END;
            )SQL");
        // Assigning even the current version asks SQLite to write. Keep
        // schema additions above, but let another connection read during
        // a write transaction on an already initialized database.
        if(version.integer(0)!=1)sql(s->db,"PRAGMA user_version=1");
        return s.release();
    } catch (...) {return nullptr;}
}
extern "C" char *vey_store_call(vey_store *s,const char *raw) {
    try {
        std::string data;
        try{
            require(s&&raw&&std::strlen(raw)<=8*1024*1024,"bad_request");
            const auto j=J::parse(raw,[](int level,J::parse_event_t,J&){
                require(level<48,"input_depth"); return true;
            });
            std::lock_guard<std::mutex> guard(s->lock);
            const auto op=field(j,"op",32);
            data=op=="window"?model_window(s->db,j):operate(s->db,j,op).dump();
        } catch(const Error&e){data=J{{"ok",false},{"error",e.what()}}.dump();}
          catch(...){data=R"({"ok":false,"error":"bad_request"})";}
        auto p=static_cast<char *>(std::malloc(data.size()+1));
        if(p)std::memcpy(p,data.c_str(),data.size()+1);
        return p;
    }catch(...){return nullptr;}
}
extern "C" void vey_store_close(vey_store *s){delete s;}
extern "C" void vey_store_release(char *s){std::free(s);}
