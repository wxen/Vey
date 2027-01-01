// SPDX-License-Identifier: MIT
// Private to engine.cpp. Search is confined to this turn's permitted candidates.
// The tool cannot read a document, enumerate the store or select a destination.
#pragma once
namespace chat_notes {
struct Search {
    std::string owner,posted;
    bool automatic=false;
    // Only records actually selected by the local ranker need another
    // storage check. No title, ID, version or permission is sent to the model.
    std::map<std::string,Json> handed;

    static bool candidateForLookup(const Json& row,int64_t time) {
        if(!row.is_object()||!row.contains("id")||!key(row.at("id"))||
           !row.contains("text")||!row.at("text").is_string()||
           (row.contains("lookupExcluded")&&row.at("lookupExcluded")!=false)||
           (row.contains("review")&&row.at("review")!=false)||
           !content(row.at("text").get_ref<const std::string&>(),8192))return false;
        if(row.contains("expiresAt")&&!row.at("expiresAt").is_null()&&
           (!stamp(row.at("expiresAt"))||row.at("expiresAt")<=time))return false;
        return true;
    }
    static bool hasCandidate(const Json& input) {
        const auto rows=input.find("memories");
        if(rows==input.end()||!rows->is_array()||rows->empty()||rows->size()>8192)return false;
        const auto time=now();
        return std::any_of(rows->begin(),rows->end(),[&](const Json& r) {
            return candidateForLookup(r,time);
        });
    }
    static bool allowed(const Json& prefs,const std::string& model,int64_t version,bool savedGrant) {
        if(!prefs.is_object()||!prefs.value("notes",false)||prefs.value("model","")!=model||
           prefs.value("modelVersion",int64_t(-1))!=version)return false;
        const auto disabled=prefs.find("disabledChatTools");
        if(disabled!=prefs.end()&&(!disabled->is_array()||
           std::find(disabled->begin(),disabled->end(),"memory_search")!=disabled->end()))return false;
        if(!savedGrant)return true;
        const auto route=prefs.find("noteRoute");
        return !prefs.value("confirmEvery",false)&&route!=prefs.end()&&route->is_object()&&
            route->value("id","")==model&&route->value("version",int64_t(-1))==version;
    }
    void bind(const Json& input,const Json& prefs,const std::string& model,int64_t version) {
        const auto& grant=input.at("noteLookup");
        check(grant.is_object()&&grant.size()==2&&grant.contains("owner")&&key(grant.at("owner"))&&
              grant.contains("version")&&stamp(grant.at("version"))&&grant.at("version")==version,"consent");
        owner=id(grant,"owner");
        check(owner.size()<=57&&input.value("noteOwner",owner)==owner,"consent");
        const auto mode=input.value("lookupConsent","");
        automatic=mode=="saved";
        check((automatic||mode=="reviewed")&&allowed(prefs,model,version,automatic)&&
              (!input.value("automaticNotes",false)||automatic)&&
              (!input.value("publicReads",false)||automatic),"consent");
        check(input.contains("memoryRevision")&&stamp(input.at("memoryRevision"))&&
              input.at("memoryRevision")==memoryRevision.load(),"memory_revoked");
        posted=input.at("messages").back().at("content").get<std::string>();
        check(!posted.empty(),"consent");
    }

    // Under storageMutex, immediately before delivering the results. This
    // includes the first turn of a chat whose record did not exist at preview.
    void verify(Host& host,const std::string& model,int64_t version) const {
        if(owner.empty())return;
        check(allowed(read(host,"data-prefs"),model,version,automatic),"memory_revoked");
        if(handed.empty())return;
        const auto index=read(host,"data-index");
        const auto thread=read(host,"data-thread-"+owner);
        check(saved(index,thread,owner)&&index.value("last","")==owner,"memory_revoked");
        const auto& pending=thread.at("messages").back();
        check(available(pending)&&pending.value("role","")=="user"&&pending.value("pending",false)&&
              pending.contains("text")&&pending.at("text")==posted,"memory_revoked");
        const auto ignored=exclusions(thread);
        const auto globals=read(host,"data-memory");
        const auto notes=unique(globals);
        const auto linked=thread.find(links);
        if(linked!=thread.end())structure(*linked,owner,ignored);
        for(const auto& [name,row]:handed) {
            check(!ignored.count(name),"memory_revoked");
            if(local(name)) {
                check(linked!=thread.end(),"memory_revoked");
                const auto item=locate(*linked,name);
                check(item!=linked->end()&&!item->value("review",false),"memory_revoked");
                const auto* source=sourceOf(*item,notes);
                check(source&&item->at("text")==row.at("text")&&item->at("updated")==row.at("updated"),
                      "memory_revoked");
                continue;
            }
            const auto found=notes.find(name);
            check(found!=notes.end()&&found->second,"memory_revoked");
            const auto& stored=*found->second;
            check(available(stored)&&!stored.value("review",false)&&stored.at("text")==row.at("text"),
                  "memory_revoked");
            for(const auto field:{"updated","expiresAt"}) {
                const auto a=stored.find(field),b=row.find(field);
                if(a==stored.end()||a->is_null())check(b==row.end()||b->is_null(),"memory_revoked");
                else check(stamp(*a)&&b!=row.end()&&*a==*b,"memory_revoked");
            }
            check(candidateForLookup(stored,now()),"memory_revoked");
        }
    }

    // One assistant message of validated local lookups only. Reference the
    // producing lookup and its visible notes array, never a private record ID.
    struct Batch {
        size_t count=0,lookup=0,held=0;
        std::map<std::string,std::pair<size_t,size_t>> delivered;
    };
    static bool validQuery(const std::string& query) {
        return query.size()<=2048&&visibleReply(query)&&printable(query);
    }

    // The SDK uses a pin to include a note unconditionally at the beginning of a
    // reply. A later search needs a real match even if a note was pinned.
    template<class Cost>
    Json find(const Json& input,const Json& args,double& deadline,Cost cost,size_t room,Batch& batch) {
        check(!owner.empty(),"consent");
        const auto& query=args.at("query").get_ref<const std::string&>();
        if(!validQuery(query))
            return {{"error","invalid_arguments"},{"message","Use a short, specific topic."}};
        // Compaction must not change admission of later sibling results.
        const bool last=batch.count&&++batch.lookup==batch.count;
        const auto originalRoom=room-std::min(room,batch.held);
        const auto time=now();
        Json request{{"op","retrieve"},{"query",query},{"memory_limit",4},{"memories",Json::array()}};
        const auto& rows=input.at("memories");
        const auto candidates=unique(rows);
        for(const auto& item:candidates) {
            const auto* row=item.second;
            if(!row||!available(*row)||!candidateForLookup(*row,time))continue;
            Json entry{{"id",item.first},{"text",row->at("text")}};
            for(const auto key:{"updated","tags"})if(row->contains(key))entry[key]=row->at(key);
            request["memories"].push_back(std::move(entry));
        }
        const auto result=agent(request);
        Json answer{{"notes",Json::array()}};
        std::vector<size_t> omitted;
        Json refs;
        size_t bytes=0;
        for(const auto& hit:result.at("records")) {
            const auto& name=hit.at("id").get_ref<const std::string&>();
            const auto& row=*candidates.at(name);
            const auto& text=row.at("text").get_ref<const std::string&>();
            check(row.at("text")==hit.at("text"),"memory_revoked");
            if(bytes+text.size()>8192){answer["limited"]=true;break;}
            answer["notes"].push_back(text);
            const auto spent=cost(answer);
            if(spent+16>originalRoom) {
                // Only a single new final hit can spend this batch's savings.
                // Its charge must replace the exact cost of the clipped reply.
                Json clipped{{"notes",Json::array()},{"limited",true}};
                const auto ceiling=last&&result.at("records").size()==1&&!batch.delivered.count(name)
                    ?batch.held+cost(clipped):0;
                if(spent>ceiling||spent+16>room) {
                    answer["notes"].erase(answer["notes"].end()-1);
                    answer["limited"]=true;
                    break;
                }
                batch.held=ceiling-spent;
            }
            // A nested reference costs less than 64 wire bytes. Tiny notes
            // keep their original body. Only reference a fully admitted hit.
            if(batch.count) {
                const auto index=answer["notes"].size();
                const auto [prior,first]=batch.delivered.try_emplace(name,batch.lookup,index-omitted.size());
                if(!first&&text.size()>=64) {
                    const auto [lookup,position]=prior->second;
                    refs.push_back({{"lookup",lookup},{"note",position}});
                    omitted.push_back(index-1);
                }
            }
            bytes+=text.size();
            handed.emplace(name,row);
            if(row.contains("expiresAt")&&!row.at("expiresAt").is_null()) {
                const auto until=row.at("expiresAt").get<double>();
                if(!deadline||until<deadline)deadline=until;
            }
        }
        if(!omitted.empty()) {
            const auto original=cost(answer);
            for(auto i=omitted.rbegin();i!=omitted.rend();++i)answer["notes"].erase(*i);
            answer["also_matched_1based"]=std::move(refs);
            const auto actual=cost(answer);
            check(actual<=original,"context");
            batch.held+=original-actual;
        } else if(answer.at("notes").empty()&&!answer.contains("limited"))
            answer["message"]="No permitted note matched this query. Other notes may exist.";
        return answer;
    }
};
} // namespace chat_notes
