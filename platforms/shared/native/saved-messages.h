// SPDX-License-Identifier: MIT
// Private to engine.cpp. Search the protected record in a single pass.
// Keep only the current hit and the last three eligible matching messages.
#pragma once

class SavedMessages final:public Json::json_sax_t {
    const std::string owner;
    const vey::history::Phrase term;
    const size_t before;
    const std::atomic_bool& stopped;
    size_t depth=0,position=0;
    bool hasOwner=false,hasList=false,list=false,omit=false,hasText=false,more=false;
    std::string fieldName,role;
    struct Match {
        std::string prefix,match,suffix;
        size_t position=0;
        bool user=false;
    };
    Match current;
    std::deque<Match> hits;

    void scan(const std::string& text) {
        if(stopped)fail("cancelled");
        if(position>=before||omit)return;
        const auto pos=term.find(text,[&]{if(stopped)fail("cancelled");});
        if(pos==text.npos||!chat_notes::content(text,10*1024*1024))return;
        const auto end=pos+term.size();
        size_t a=pos>256?pos-256:0,b=std::min(text.size(),end+512);
        while(a<pos&&(static_cast<unsigned char>(text[a])&0xc0)==0x80)++a;
        while(b>end&&b<text.size()&&(static_cast<unsigned char>(text[b])&0xc0)==0x80)--b;
        current={(a?"…":"")+text.substr(a,pos-a),text.substr(pos,term.size()),
                 text.substr(end,b-end)+(b<text.size()?"…":""),position};
    }
    // A payload can place privacy flags after the final message. Publish
    // nothing until the entire record and its owner have been validated.
    bool scalar(const std::string* text=nullptr,int flag=-1) {
        if(depth==0||(list&&depth==2))return false;
        if(depth!=1&&!(list&&depth==3))return true;
        if(fieldName=="temporary"||fieldName=="private"||fieldName=="privateMode"||
           fieldName=="deleted"||fieldName=="offlineDemo"||fieldName=="calculator") {
            if(flag!=0){if(depth==1)return false;omit=true;}
        } else if(depth==1) {
            if(fieldName=="messages")return false;
            if(fieldName=="id") {
                if(hasOwner||!text||*text!=owner)return false;
                hasOwner=true;
            }
        } else if(fieldName=="role") {
            if(!role.empty()||!text||text->empty()||text->size()>64)return false;
            role=*text;
        } else if(fieldName=="text") {
            if(hasText||!text)return false;
            hasText=true;
            scan(*text);
        } else if(fieldName=="failure"||fieldName=="tool_calls"||fieldName=="calls"||fieldName=="tool_call_id"||
                  (fieldName=="complete"&&flag!=1)||((fieldName=="pending"||fieldName=="unsaved"||
                   fieldName=="partial"||fieldName=="incomplete"||fieldName=="cancelled"||
                   fieldName=="streaming"||fieldName=="refused"||fieldName=="truncated"||fieldName=="declined")&&flag!=0))omit=true;
        return true;
    }
public:
    bool start_object(size_t) override {
        if(list&&depth==2) {
            role.clear();hasText=false;omit=false;current={};
        } else if(depth&&!scalar())return false;
        return ++depth<=96;
    }
    bool end_object() override {
        if(list&&depth==3) {
            if(role.empty())return false;
            if(!omit&&(role=="user"||role=="assistant")) {
                if(!hasText)return false;
                if(!current.match.empty()) {
                    current.user=role=="user";
                    if(hits.size()==3){hits.pop_front();more=true;}
                    hits.push_back(std::move(current));
                }
            }
            ++position;
        }
        --depth;
        return true;
    }
    bool start_array(size_t) override {
        if(depth==1&&fieldName=="messages") {
            if(hasList)return false;
            hasList=list=true;
        } else if(!scalar())return false;
        return ++depth<=96;
    }
    bool end_array() override {if(--depth==1)list=false;return true;}
    bool key(std::string& value) override {
        if(stopped)fail("cancelled");
        if(depth==1||(list&&depth==3)) {
            if(value.size()>128)return false;
            fieldName=value;
        }
        return true;
    }
    bool null() override {return scalar();}
    bool boolean(bool x) override {return scalar(nullptr,x);}
    bool number_integer(number_integer_t) override {return scalar();}
    bool number_unsigned(number_unsigned_t) override {return scalar();}
    bool number_float(number_float_t,const std::string&) override {return scalar();}
    bool string(std::string& text) override {return scalar(&text);}
    bool binary(binary_t&) override {return false;}
    bool parse_error(size_t,const std::string&,const Json::exception&) override {return false;}

    SavedMessages(std::string id,std::string query,size_t end,const std::atomic_bool& cancelled)
        :owner(std::move(id)),term(std::move(query)),before(end),stopped(cancelled) {
        check(term.size()>0&&term.size()<=256);
    }
    Json find(const Bytes& raw) {
        check(raw.size()<=10*1024*1024&&raw.find('\0')==raw.npos&&Json::sax_parse(raw,this)
            &&hasOwner&&hasList,"vault");
        check(before==std::string::npos||before<=position);
        Json result=Json::array();
        for(auto it=hits.rbegin();it!=hits.rend();++it)
            result.push_back({{"position",it->position},{"role",it->user?"user":"assistant"},
                              {"prefix",it->prefix},{"match",it->match},{"suffix",it->suffix}});
        return {{"hits",std::move(result)},{"more",more}};
    }
};
