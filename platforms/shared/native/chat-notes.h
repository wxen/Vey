// SPDX-License-Identifier: MIT
// Internal to engine.cpp. All record access below holds storageMutex.
// The notebook remains a global array. A private correction lives only in
// its owner's thread, next to the exclusion that it replaces.
#pragma once
namespace chat_notes {
constexpr auto epoch="_veyEpoch";
constexpr auto links="_veyCorrections";
constexpr auto view="_veyNoteView";
constexpr auto prefix="~vey.here.";
constexpr int64_t maxStamp=9007199254740991LL;

// The host has one protected profile per process. After a read or a successful
// write of a plain thread, the two ordinary turn saves need no extra read.
std::string lastPlain;

bool local(const std::string& key) {return key.rfind(prefix,0)==0;}
int64_t now() {
    return std::chrono::duration_cast<std::chrono::milliseconds>(
        std::chrono::system_clock::now().time_since_epoch()).count();
}
bool stamp(const Json& value) {return value.is_number_integer()&&value>=0&&value<=maxStamp;}
bool key(const Json& value) {
    if(!value.is_string())return false;
    const auto& name=value.get_ref<const std::string&>();
    return !name.empty()&&name.size()<=256&&printable(name);
}
bool available(const Json& item) {
    if(!item.is_object())return false;
    for(const auto flag:{"temporary","private","privateMode","deleted","disabled","expired","restricted",
                         "offlineDemo","localOnly","calculator","importedHistory"})
        if(item.contains(flag)&&!item.at(flag).is_null()&&item.at(flag)!=false)return false;
    return (!item.contains("scope")||item.at("scope").is_null()||item.at("scope")=="")&&
           (!item.contains("enabled")||item.at("enabled")==true);
}
bool content(const std::string& text,size_t limit,bool empty=false) {
    return text.size()<=limit&&text.find('\0')==text.npos&&(empty||visibleReply(text))&&
        text.find("eyJhbGciOiJkaXIiLCJlbmMiOiJBMjU2R0NNIiwidHlwIjoidmV5LXRyYW5zZmVyK2p3ZSJ9..")==text.npos;
}
std::string fresh() {
    static std::random_device random;
    std::string result;
    for(int i=0;i<3;++i) {
        auto part=random();
        for(int k=0;k<8;++k,part>>=4)result.push_back("0123456789abcdef"[part&15]);
    }
    return result;
}
using Lookup=std::map<std::string,const Json*>;
Lookup unique(const Json& notes) {
    Lookup rows;
    if(notes.is_array())for(const auto& item:notes)if(item.contains("id")&&key(item.at("id"))) {
        auto [it,first]=rows.emplace(item.at("id").get<std::string>(),&item);
        if(!first)it->second=nullptr;
    }
    return rows;
}
Json read(Host& host,const std::string& name) {
    const auto raw=host.read(name);
    return raw.empty()?Json():decode(raw,"vault");
}
void hideEpochs(Json& records) {
    if(records.is_array())for(auto& item:records)if(item.is_object())item.erase(epoch);
}
// A renderer must never choose or replay a generation. Legacy records are
// left byte-equivalent until edited. Unrelated edits preserve every stamp.
void revise(Host& host,Json& next) {
    if(!next.is_array()||next.empty())return;
    const auto old=read(host,"data-memory");
    const auto rows=unique(old);
    for(auto& entry:next) {
        if(!entry.is_object())continue;
        entry.erase(epoch);
        if(!entry.contains("id")||!key(entry.at("id")))continue;
        const auto& name=entry.at("id").get_ref<const std::string&>();
        check(!local(name),"invalid");
        const auto prior=rows.find(name);
        if(prior!=rows.end()&&prior->second) {
            const auto& before=*prior->second;
            if(before.contains(epoch))entry[epoch]=before.at(epoch);
            if(entry==before)continue;
        }
        entry[epoch]=fresh();
    }
}
bool original(const Json& note) {
    if(!available(note)||!note.contains("id")||!key(note.at("id"))||
       local(note.at("id").get_ref<const std::string&>())||!note.contains("updated")||!stamp(note.at("updated"))||
       !note.contains("text")||!note.at("text").is_string()||
       !content(note.at("text").get_ref<const std::string&>(),8192))return false;
    if(note.contains(epoch)) {
        if(!note.at(epoch).is_string())return false;
        const auto& token=note.at(epoch).get_ref<const std::string&>();
        if(token.size()!=24||token.find_first_not_of("0123456789abcdef")!=token.npos)return false;
    }
    const auto end=note.find("expiresAt");
    return end==note.end()||end->is_null()||(stamp(*end)&&*end>now());
}
bool saved(const Json& index,const Json& thread,const std::string& owner) {
    if(!safeId(owner)||owner.size()>57||!available(thread)||thread.value("id","")!=owner||
       !thread.contains("messages")||!thread.at("messages").is_array()||thread.at("messages").empty()||
       !index.contains("items")||!index.at("items").is_array())return false;
    bool found=false;
    for(const auto& row:index.at("items"))if(row.is_object()&&row.value("id","")==owner) {
        if(found||!available(row))return false;
        found=true;
    }
    return found;
}
bool active(const Json& index,const Json& prefs,const std::string& owner) {
    // Opening the configured home chat at startup does not rewrite last.
    return index.value("last","")==owner||
           (prefs.is_object()&&prefs.value("persistent",false)&&prefs.value("home","")==owner);
}
std::set<std::string> exclusions(const Json& thread) {
    std::set<std::string> ids;
    if(!thread.contains("excludedNoteIds"))return ids;
    const auto& rows=thread.at("excludedNoteIds");
    check(rows.is_array()&&rows.size()<=512,"memory_revoked");
    for(const auto& row:rows)check(key(row)&&ids.insert(row.get<std::string>()).second,"memory_revoked");
    return ids;
}
void structure(const Json& rows,const std::string& owner,const std::set<std::string>& ignored) {
    check(rows.is_array()&&rows.size()<=512,"memory_revoked");
    std::set<std::string> sources,ids;
    for(const auto& row:rows) {
        const auto name=row.value("id",""),source=row.value("source","");
        check(local(name)&&!local(source)&&ignored.count(source)&&ids.insert(name).second&&
              sources.insert(source).second&&row.value("scope","")==owner&&stamp(row.at("updated"))&&
              stamp(row.at("sourceUpdated"))&&row.at("sourceEpoch").is_string()&&
              content(row.at("title").get_ref<const std::string&>(),1024,true)&&
              content(row.at("text").get_ref<const std::string&>(),8192),"memory_revoked");
    }
}
const Json* sourceOf(const Json& row,const Lookup& notes) {
    auto found=notes.find(row.at("source").get_ref<const std::string&>());
    if(found==notes.end()||!found->second||notes.count(row.at("id").get_ref<const std::string&>()))return nullptr;
    const auto& note=*found->second;
    if(!original(note)||row.at("sourceUpdated")!=note.at("updated")||
       row.at("sourceEpoch")!=note.value(epoch,"")||row.at("text")==note.at("text"))return nullptr;
    // A changed or removed deadline must not prolong a local exception,
    // including after a legacy writer has rewritten the source record.
    const bool expires=note.contains("expiresAt")&&!note.at("expiresAt").is_null();
    if(row.contains("sourceExpires")!=expires||(expires&&row.at("sourceExpires")!=note.at("expiresAt")))return nullptr;
    return &note;
}
Json candidate(const Json& row,const Json& source) {
    Json value{{"id",row.at("id")},{"text",row.at("text")},{"scope",row.at("scope")},{"updated",row.at("updated")}};
    if(source.contains("expiresAt")&&!source.at("expiresAt").is_null())value["expiresAt"]=source.at("expiresAt");
    return value;
}
Json projection(const Json& rows,const Lookup& notes) {
    Json visible=Json::array();
    for(const auto& row:rows) {
        const auto source=sourceOf(row,notes);
        Json value=source?candidate(row,*source):Json{{"id",row.at("id")},{"scope",row.at("scope")},{"updated",row.at("updated")}};
        value["source"]=row.at("source");
        value["sourceUpdated"]=row.at("sourceUpdated");
        value["active"]=source!=nullptr;
        if(source)value["title"]=row.at("title");
        visible.push_back(std::move(value));
    }
    return {{"entries",std::move(visible)},{"bytes",rows.empty()?size_t(0):rows.dump().size()+24}};
}
void expose(Host& host,Json& thread,const std::string& owner,bool include) {
    if(!thread.is_object())return;
    thread.erase(view);
    if(!thread.contains(links))return;
    auto records=std::move(thread.at(links));thread.erase(links);
    if(!include||!saved(read(host,"data-index"),thread,owner))return;
    structure(records,owner,exclusions(thread));
    const auto globals=read(host,"data-memory");
    thread[view]=projection(records,unique(globals));
}
// Ordinary transcript updates have no authority to create, modify or
// unlock a correction. A stale writer cannot restore an excluded source.
bool preserve(Host& host,const std::string& name,Json& thread) {
    check(!thread.contains(links)&&!thread.contains(view),"memory_revoked");
    if(lastPlain==name)return false;
    const auto prior=read(host,name);
    if(!prior.contains(links))return false;
    const auto owner=name.substr(12);
    check(thread.value("id","")==owner&&prior.value("id","")==owner,"memory_revoked");
    structure(prior.at(links),owner,exclusions(thread));
    thread[links]=prior.at(links);
    return true;
}
void verifyReceiptAt(const Json& at,const Json& reply,const Json& thread,const Json& source) {
    check(stamp(at)&&at<thread.at("messages").size(),"memory_revoked");
    if(thread.contains("branch")&&!thread.at("branch").is_null()) {
        const auto& fork=thread.at("branch").at("position");
        check(stamp(fork)&&at>fork,"memory_revoked");
    }
    const auto& message=thread.at("messages").at(at.get<size_t>());
    check(available(message)&&message==reply&&message.value("role","")=="assistant"&&
          visibleReply(message.at("text").get_ref<const std::string&>())&&message.value("complete",true)&&
          !message.contains("failure")&&!message.value("partial",false)&&!message.value("incomplete",false)&&
          !message.value("pending",false),"memory_revoked");
    const auto& receipt=message.at("initialContext");
    const auto& refs=receipt.at("notes");
    const auto& count=message.at("info").at("memoryCount");
    check(stamp(receipt.at("version"))&&receipt.at("version")==1&&refs.is_array()&&refs.size()<=64&&
          stamp(count)&&count==refs.size(),"memory_revoked");
    std::set<std::string> seen;
    bool matched=false;
    for(const auto& ref:refs) {
        check(ref.contains("id")&&key(ref.at("id"))&&!ref.value("ambiguous",false)&&
              seen.insert(ref.at("id").get<std::string>()).second,"memory_revoked");
        if(ref.at("id")==source.at("id"))
            matched=ref.contains("updated")&&stamp(ref.at("updated"))&&ref.at("updated")==source.at("updated");
    }
    check(matched,"memory_revoked");
}
void verifyReceipt(const Json& input,const Json& thread,const Json& source) {
    verifyReceiptAt(input.at("position"),input.at("reply"),thread,source);
}
// One protected record commit. Compute the complete response and check
// the full storage size before attempting the only write.
Json change(Host& host,const Json& input) {
    const auto before=memoryRevision.load();
    check(input.contains("memoryRevision")&&stamp(input.at("memoryRevision"))&&
          input.at("memoryRevision")==before,"memory_revoked");
    const auto owner=id(input,"owner"),source=field(input,"source",256),op=field(input,"action",12);
    check(!local(source)&&owner.size()<=57,"memory_revoked");
    const auto name="data-thread-"+owner;
    auto thread=read(host,name);
    const auto index=read(host,"data-index");
    check(saved(index,thread,owner)&&
          (index.value("last","")==owner||active(index,read(host,"data-prefs"),owner)),"memory_revoked");
    const auto globals=read(host,"data-memory");
    const auto notes=unique(globals);
    auto ignored=exclusions(thread);
    Json rows=thread.value(links,Json::array());
    structure(rows,owner,ignored);
    auto link=std::find_if(rows.begin(),rows.end(),[&](const Json& value){return value.at("source")==source;});
    if(op=="correct") {
        auto entry=notes.find(source);
        check(link==rows.end()&&!ignored.count(source)&&entry!=notes.end()&&entry->second&&original(*entry->second),"memory_revoked");
        const auto& note=*entry->second;
        auto shown=note;shown.erase(epoch);
        check(shown==input.at("original"),"memory_revoked");
        verifyReceipt(input,thread,note);
        const auto replacement=std::string(prefix)+fresh();
        check(!notes.count(replacement)&&ignored.insert(source).second&&ignored.size()<=512,"context_record");
        rows.push_back({{"id",replacement},{"scope",owner},{"source",source},{"sourceUpdated",note.at("updated")},
                        {"sourceEpoch",note.value(epoch,"")},{"updated",now()}});
        link=rows.end()-1;
        if(note.contains("expiresAt")&&!note.at("expiresAt").is_null())(*link)["sourceExpires"]=note.at("expiresAt");
    } else {
        check(link!=rows.end()&&link->at("id")==input.at("localId")&&link->at("updated")==input.at("updated"),"memory_revoked");
        if(op!="remove")check(sourceOf(*link,notes)!=nullptr,"memory_revoked");
        if(op=="restore")ignored.erase(source);
        if(op=="remove"||op=="restore")rows.erase(link);
        else {
            check(op=="edit"&&link->at("updated")<maxStamp,"memory_revoked");
            (*link)["updated"]=std::max(now(),link->at("updated").get<int64_t>()+1);
        }
    }
    if(op=="correct"||op=="edit") {
        const auto title=input.value("title",""),text=input.value("text","");
        check(content(title,1024,true)&&content(text,8192)&&text!=notes.at(source)->at("text"),"invalid");
        (*link)["title"]=title;(*link)["text"]=text;
        if(input.value("review",false))(*link)["review"]=true;
        else link->erase("review");
    }
    structure(rows,owner,ignored);
    if(rows.empty())thread.erase(links);else thread[links]=rows;
    if(ignored.empty())thread.erase("excludedNoteIds");else thread["excludedNoteIds"]=ignored;
    const auto raw=thread.dump();
    check(raw.size()<=10*1024*1024,"context_record");
    Json result{{"previous",before},{"revision",before+1},{"view",projection(rows,notes)},{"excluded",ignored}};
    host.write(name,raw);
    lastPlain.clear();
    ++memoryRevision;
    return result;
}
// After research merges its reports, the final planner sees a rewritten
// prompt. Bind the unmodified typed question using the stored UTF-16 boundary.
bool matchesPending(const Json& pending,const std::string& posted,bool research) {
    const auto& text=pending.at("text").get_ref<const std::string&>();
    if(!research||!pending.value("hasAttachment",false))return text==posted;
    const auto& end=pending.at("typedEnd");
    if(!stamp(end)||posted.empty()||text.compare(0,posted.size(),posted)!=0||
       text.compare(posted.size(),2,"\n\n")!=0)return false;
    size_t units=0;
    for(unsigned char c:posted)if((c&0xc0)!=0x80)units+=c>=0xf0?2:1;
    // For a file without typed text the tool query is the attachment label.
    return end==0?pending.at("fileAt")==units+2:end==units;
}

// A lease belongs to one native command. Only selected corrections survive
// planning. Live stream events use Task::live's atomic generation/deadline.
struct Lease {
    std::string owner,posted;
    bool sending=false,research=false;
    std::map<std::string,Json> expected,originals;
    std::set<std::string> sensitive;
    // These fields exist only during an explicit one-reply file review.
    // Bind the current text and prior saved receipt to the same account.
    Json choice;
    std::string prior,recipient,typed;
    size_t fileAt=0;
    void bindChoice(const Json& input) {
        choice=input.at("replyCorrection");
        check(choice.is_object()&&choice.size()==5&&key(choice.at("id"))&&stamp(choice.at("updated"))&&
              stamp(choice.at("position"))&&stamp(choice.at("version"))&&choice.at("slots").is_array()&&
              choice.at("slots").size()<=4&&expected.count(choice.at("id").get<std::string>())&&
              (sending||input.at("op")=="context.preview"),"memory_revoked");
        recipient=id(input,"serviceId");
        const auto& messages=input.at("messages");
        check(messages.size()>=3&&messages.at(messages.size()-2).at("role")=="assistant","memory_revoked");
        prior=messages.at(messages.size()-2).at("content").get<std::string>();
        typed=input.at("toolQuery").get<std::string>();
        const auto& text=messages.back().at("content").get_ref<const std::string&>();
        check(visibleReply(typed)&&text.compare(0,typed.size(),typed)==0,"consent");
        for(std::string_view divider:{"\n\nAttached text\n\n","\n\n已附加文本\n\n","\n\n添付テキスト\n\n"}) {
            const auto end=typed.size()+divider.size();
            if(text.size()<=end||text.compare(typed.size(),divider.size(),divider)!=0)continue;
            for(unsigned char c:std::string_view(text).substr(0,end))if((c&0xc0)!=0x80)fileAt+=c>=0xf0?2:1;
            break;
        }
        check(fileAt>0,"consent");
    }
    void verify(Host& host,const Json* incoming=nullptr) {
        if(expected.empty())return;
        const auto prefs=read(host,"data-prefs");
        check(prefs.contains("notes")&&prefs.at("notes")==true,"memory_revoked");
        const auto index=read(host,"data-index");
        const auto thread=read(host,"data-thread-"+owner);
        check(saved(index,thread,owner)&&thread.contains(links)&&active(index,prefs,owner),"memory_revoked");
        if(sending) {
            const auto& pending=thread.at("messages").back();
            check(index.value("last","")==owner&&pending.value("role","")=="user"&&pending.value("pending",false)&&
                  pending.at("text").is_string()&&available(pending),"memory_revoked");
            check(matchesPending(pending,posted,research),"memory_revoked");
            if(!choice.is_null())check(pending.value("hasAttachment",false)&&!pending.contains("photo")&&
                pending.at("fileAt")==fileAt&&matchesPending(pending,typed,true),"memory_revoked");
        }
        const auto ignored=exclusions(thread);
        if(incoming)for(const auto& item:*incoming)if(item.contains("id")&&item.at("id").is_string())
            check(!ignored.count(item.at("id").get_ref<const std::string&>()),"memory_revoked");
        const auto& rows=thread.at(links);
        structure(rows,owner,ignored);
        const auto globals=read(host,"data-memory");
        const auto notes=unique(globals);
        size_t matched=0;
        for(const auto& row:rows) {
            const auto& key=row.at("id").get_ref<const std::string&>();
            const auto wanted=expected.find(key);
            if(wanted==expected.end())continue;
            auto source=sourceOf(row,notes);
            check(source&&!ignored.count(key)&&candidate(row,*source)==wanted->second,"memory_revoked");
            if(!choice.is_null()&&choice.at("id")==key) {
                const auto& at=choice.at("position");
                const auto& list=thread.at("messages");
                const auto& route=thread.at("historyRoute");
                check(at.get<uint64_t>()+(sending?2:1)==list.size()&&choice.at("updated")==row.at("updated")&&
                      prefs.at("model")==recipient&&prefs.at("modelVersion")==choice.at("version")&&
                      route.at("id")==recipient&&route.at("version")==choice.at("version"),"memory_revoked");
                const auto& reply=list.at(at.get<size_t>());
                const auto& refs=reply.at("initialContext").at("notes");
                check(refs.is_array()&&refs.size()==1&&reply.at("text")==prior&&!reply.value("unsaved",false)&&
                      !reply.at("info").value("switched",false),"memory_revoked");
                for(auto flag:{"refused","declined","truncated","cancelled","streaming","exclude_from_recall"})
                    check(!reply.value(flag,false),"memory_revoked");
                verifyReceiptAt(at,reply,thread,refs.front().at("id")==key?row:*source);
            }
            if(incoming) {
                originals[key]=*source;
                if(row.value("review",false))sensitive.insert(key);
            } else check(originals.at(key)==*source&&row.value("review",false)==(sensitive.count(key)>0),"memory_revoked");
            ++matched;
        }
        check(matched==expected.size(),"memory_revoked");
    }
    void bind(Host& host,Json& input,bool localModel=false) {
        auto items=input.find("memories");
        if(items==input.end()||!items->is_array())return;
        for(auto& row:*items) {
            if(!row.contains("id")||!row.at("id").is_string())continue;
            const auto& name=row.at("id").get_ref<const std::string&>();
            if(!local(name))continue;
            auto clean=row;clean.erase("review");
            check(expected.emplace(name,std::move(clean)).second&&expected.size()<=512,"memory_revoked");
        }
        if(expected.empty())return;
        check(!localModel&&!input.value("temporary",false)&&!input.value("private",false)&&
              !input.value("privateMode",false)&&!input.value("researchWorker",false)&&
              input.contains("noteOwner")&&input.contains("memoryRevision"),"memory_revoked");
        owner=id(input,"noteOwner");
        sending=input.value("op","")=="chat";
        if(input.contains("replyCorrection"))bindChoice(input);
        if(sending) {
            research=input.value("research",false);
            check(input.contains(research?"approvedMainTools":"approvedContext"),"consent");
            posted=research?input.value("toolQuery",""):input.at("messages").back().at("content").get<std::string>();
        }
        Lock lock(storageMutex);
        check(input.at("memoryRevision").is_number_integer()&&input.at("memoryRevision")==memoryRevision.load(),
              "memory_revoked");
        verify(host,&*items);
        // Only these exact, verified scoped values can enter the existing
        // global-only planner. No owner, title or source metadata goes to it.
        for(auto& row:*items)if(row.contains("id")&&row.at("id").is_string()) {
            const auto& name=row.at("id").get_ref<const std::string&>();
            if(!expected.count(name))continue;
            row.erase("scope");
            // A review flag saved by the editor cannot be dropped by
            // omitting that field from a later automatic handoff.
            if(sensitive.count(name))row["review"]=true;
        }
    }
    void select(const Json& refs) {
        if(expected.empty())return;
        std::set<std::string> keep;
        for(const auto& ref:refs)keep.insert(ref.at("id").get<std::string>());
        for(auto it=expected.begin();it!=expected.end();) {
            if(keep.count(it->first))++it;
            else {originals.erase(it->first);it=expected.erase(it);}
        }
        if(expected.empty())posted.clear();
    }
};
} // namespace chat_notes
