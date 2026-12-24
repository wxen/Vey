// SPDX-License-Identifier: MIT
import Foundation

// Only Connectors.fetch uses this alias. No URLSession or device credentials are involved.
extension Connectors { typealias Wire = WebResponder }

private actor WebLog {
    static let shared = WebLog()
    var approvals = [Decision]()
    var requests = [URLRequest]()
    var cancelled = false
    var responseCode = 200
    func setResponse(_ code: Int) { responseCode = code }
    func clear() { approvals = []; requests = []; cancelled = false; responseCode = 200 }
    func decide(_ decision: Decision, allow: Bool) -> Bool { approvals.append(decision);return allow }
    func record(_ request: URLRequest) throws {
        requests.append(request)
        if cancelled { throw CancellationError() }
    }
    func interrupt() { cancelled = true }
    func data() -> ([Decision],[URLRequest]) { (approvals,requests) }
}

enum WebResponder {
    static let target = "https://example.com/a"
    static func data(_ request: URLRequest, route: ServiceRoute, limit: Int) async throws -> (Data, HTTPURLResponse) {
        try await WebLog.shared.record(request)
        precondition(route.accepts(request.url!) && !route.directOnProxyAuth && limit <= 3 * 1024 * 1024)
        let path = request.url!.path
        let source = ["title":"One","url":target]
        var result: Object = [:]
        if route.provider == "exa" {
            if path == "/contents" {
                result = ["statuses":[["id":target,"status":"success"]],
                          "results":[source.merging(["text":"Read result"]) { $1 }]]
            } else {
                precondition(path == "/search")
                result = ["results":[["url":target, "title":"One", "highlights":["English", "中文", "日本語"]] as Object]]
            }
        } else if route.provider == "tavily" {
            precondition(path == "/search" || path == "/extract")
            result = ["results":[source.merging([path == "/search" ? "content" : "raw_content":"Text from a fixture"]) { $1 }]]
        } else if route.provider == "brave" {
            precondition(path == "/res/v1/web/search")
            result = ["type":"search","web":["results":[source.merging(["description":"Brief excerpt"]) { $1 }]]]
        } else { preconditionFailure("Unexpected destination") }
        let data = try JSONSerialization.data(withJSONObject: result)
        let code = await WebLog.shared.responseCode
        return (data, HTTPURLResponse(url: request.url!, statusCode: code, httpVersion: nil, headerFields: nil)!)
    }
}

extension Integration {
    static func webService(_ provider: String, trial: Bool = false) -> Service {
        var item = Service.preset(.search,provider)
        item.id = provider + (trial ? "-trial" : "-paid")
        if trial { item.webTrial = true }
        else { item.keyID = "fixture-web-key" }
        return item
    }
    @MainActor static func disclosureChecks() throws {
        let app = Session()
        let model = Service.preset(.chat, "deepseek")
        let exa = webService("exa"), tavily = webService("tavily", trial:true), brave = webService("brave")
        app.prefs.services = [model,exa,tavily,brave]
        app.prefs.enabledTools = true
        app.prefs.selectedChat = model.id
        app.prefs.choose(.binding(tavily), for: .read)
        app.prefs.choose(.binding(brave), for: .search)
        let regular = try app.disclosure(.chat)!
        precondition(regular.recipients.contains{$0.name == app.prefs.webTitle(tavily)})
        precondition(!regular.recipients.contains{$0.name == brave.title || $0.name == exa.title})
        precondition(!regular.fingerprint.contains("synthetic-online") && !regular.fingerprint.contains(app.draft))
        app.current.privateMode = true
        let temporary = try app.disclosure(.chat)!
        precondition(temporary.recipients.contains{$0.name == brave.title})
        app.current.privateMode = false
        app.prefs.choose(.disabled, for: .read)
        app.approve(regular, remember:true)
        precondition(app.lastPlan == nil && app.prefs.approvals.isEmpty)
        app.mode = .research
        app.researchPlan.search = true
        app.prefs.choose(.binding(tavily), for: .research)
        let research = try app.disclosure(.research)!
        precondition(research.recipients.contains{$0.name == app.prefs.webTitle(tavily)})
        precondition(!research.recipients.contains{$0.name == brave.title || $0.name == exa.title})
        app.researchPlan.search = false
        let offline = try app.disclosure(.research)!
        precondition(offline.recipients.count == 1 && offline.recipients.first?.name == model.title)
        app.approve(research,remember:true)
        precondition(app.lastPlan == nil)
    }

    static func webRouting() async throws {
        try await disclosureChecks()
        let exa = webService("exa"), tavily = webService("tavily"), trial = webService("tavily", trial:true)
        let brave = webService("brave")
        let query = "C++ & 海"
        let original = WebResponder.target
        var prefs = Preferences()
        prefs.services = [trial, tavily, brave, exa]
        prefs.alwaysAllowReadTools = true
        prefs.enabledTools = true
        precondition(prefs.endpoint(.search, privateMode: false) == .configured(exa))
        precondition(prefs.endpoint(.research, privateMode: false) == .configured(exa))
        precondition(prefs.endpoint(.read, privateMode: false) == .builtin)
        prefs.choose(.binding(trial),for: .search)
        prefs.choose(.binding(exa),for: .read)
        let saved = try JSONEncoder().encode(prefs)
        let restored = try JSONDecoder().decode(Preferences.self,from:saved)
        precondition(restored == prefs)
        var missing = prefs
        missing.services.removeAll{$0.id==trial.id}
        precondition(missing.endpoint(.search, privateMode:false) == .unavailable)
        precondition(missing.endpoint(.read, privateMode:false) == .configured(exa))
        for use in WebUse.allCases {
            var replacement = prefs
            replacement.choose(.binding(exa), for: use)
            replacement.services[3].keyID = "different-account"
            precondition(replacement.endpoint(use, privateMode: false) == .unavailable)
        }
        precondition(prefs.webTitle(tavily) != prefs.webTitle(trial))
        missing = prefs
        missing.services[0].webTrial = nil
        missing.services[0].keyID = "fixture-web-key"
        precondition(missing.endpoint(.search, privateMode:false) == .unavailable)
        var wrong = trial
        wrong.baseURL = "https://alternate.example"
        precondition((try? wrong.validated()) == nil)
        wrong = trial
        wrong.keyID = "fixture-web-key"
        precondition((try? wrong.validated()) == nil)
        precondition((try? prefs.route(trial,transientKey:"synthetic-online")) == nil)
        let local = prefs.forChat(preferred:nil,requireLocal:true)
        for use in WebUse.allCases {
            precondition(local.endpoint(use, privateMode:true) == .disabled)
        }
        precondition(!brave.supports(.read) && !brave.supports(.research))
        var routed = prefs
        routed.proxies = [ProxyProfile(name:"Example route",secretID:"fixture-web-proxy")]
        routed.bindProxy(trial.id,proxy:routed.proxies[0].id,fallback:true)
        let trialRoute = try routed.route(routed.services[0])
        precondition(trialRoute.proxyURL != nil && trialRoute.directOnProxyAuth && trialRoute.apiKey.isEmpty)
        routed.proxies = []
        precondition((try? routed.route(routed.services[0])) == nil)
        let db = LocalStore(at:URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathExtension("web"),origin:"web")
        for service in [exa,tavily,trial,brave] {
            for use in [WebUse.search,.read] where service.supports(use) {
                var settings=prefs
                settings.choose(.binding(service),for:use)
                let privacy = service.provider=="brave"
                let search = use == .search
                let name = search ? "web_search" : "page_read"
                let args = search ? ["query":query] : ["url":original]
                for grant in [false,true] {
                    await WebLog.shared.clear()
                    var bench = ToolBench(prefs:settings,store:db,memories:[],documents:[],events:{ _ in },
                        allow:{ await WebLog.shared.decide($0,allow:grant) },exchangeID:uuid(),privateMode:privacy,scope:"web")
                    try await bench.setup("Search the web and read https://example.com/a",research:false)
                    precondition(bench.selected.filter{$0.string("name")==name}.count==1)
                    let value=try await bench.run(["id":uuid(),"name":name,"arguments":args])
                    let (permissions,requests) = await WebLog.shared.data()
                    precondition(permissions.count==1 && permissions[0].destination.contains(service.title))
                    precondition(!permissions[0].destination.contains("synthetic-online"))
                    guard grant else {precondition(requests.isEmpty && value.outcome == .declined);continue}
                    precondition(requests.count==1 && value.outcome == (search ? .matches(1) : .completed))
                    let request=requests[0], url=request.url!
                    precondition(url.host==URL(string:service.baseURL)?.host && !url.absoluteString.contains("synthetic-online"))
                    if service.provider=="brave" {
                        precondition(request.httpMethod=="GET" && request.httpBody==nil)
                        precondition(request.value(forHTTPHeaderField:"X-Subscription-Token")=="synthetic-online")
                        precondition(URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first{$0.name=="q"}?.value==query)
                    } else {
                        let body=try Native.object(request.httpBody!)
                        precondition(request.httpMethod=="POST")
                        if search {precondition(body.string("query")==query)}
                        else {precondition(body["urls"] as? [String]==[original])}
                        if service.provider=="exa" {precondition(request.value(forHTTPHeaderField:"x-api-key")=="synthetic-online")}
                        else if service.webTrial==true {
                            precondition(request.value(forHTTPHeaderField:"X-Tavily-Access-Mode")=="keyless")
                            precondition(request.value(forHTTPHeaderField:"Authorization")==nil)
                        } else {precondition(request.value(forHTTPHeaderField:"Authorization")=="Bearer synthetic-online")}
                    }
                    let content=value.message.string("content")
                    precondition(!content.contains("synthetic-online") && !content.isEmpty)
                    if service.provider=="exa" && search {precondition(content.contains("中文")&&content.contains("日本語"))}
                }
            }
        }
        let remote: [Object] = [["name":"web_search"],["name":"get_calendar"],["name":"page_read"]]
        precondition(ToolBench.additionalTools(remote).map{$0.string("name")} == ["get_calendar"])
        let privateCall = try WebRequest(operation:.search,value:query,route:prefs.route(tavily))
        let reflected: Object = ["results":[["url":original,"content":"Text containing synthetic-online"]]]
        let reflectedData = try JSONSerialization.data(withJSONObject:reflected)
        precondition((try? privateCall.decode(reflectedData)) == nil)
        let partial: Object = ["results":[["url":original,"content":"First"],["url":original,"content":"Copy"],["url":"bad","content":"unavailable"]]]
        let completed = try privateCall.decode(JSONSerialization.data(withJSONObject:partial))
        precondition(completed.items.count == 1 && completed.failedCount == 1)
        var off = prefs
        for use in WebUse.allCases { off.choose(.disabled,for:use) }
        for privateMode in [true,false] {
            for restricted in [off,prefs.forChat(preferred:nil,requireLocal:true)] {
                var bench = ToolBench(prefs:restricted,store:db,memories:[],documents:[],events:{ _ in },
                    allow:{ _ in false },exchangeID:uuid(),privateMode:privateMode,scope:"local")
                try await bench.setup("Search the web and read a page",research:false)
                precondition(!bench.selected.contains{["web_search","page_read"].contains($0.string("name"))})
            }
        }
        let call = try WebRequest(operation:.read,value:original,route:prefs.route(trial))
        let bad: Object=["failed_results":[["url":original]],"results":[["url":original,"raw_content":"unusable"]]]
        let encoded=try JSONSerialization.data(withJSONObject:bad)
        precondition((try? call.decode(encoded)) == nil)
        precondition((try? call.decode(Data(count:call.byteLimit+1))) == nil)
        precondition((try? WebRequest(operation:.read,value:"http://127.0.0.1/",route:prefs.route(trial)))==nil)
        let invalidLinks = ["https://example.com/a?key=value","https://example.com/a#section",
                            "https://example.com/session/opaque","https://example.com/" + String(repeating:"a",count:40)]
        for link in invalidLinks {
            precondition((try? WebRequest(operation:.read,value:link,route:prefs.route(trial)))==nil)
        }
        let duplicate = Data(#"{"results":[],"results":[{"url":"https://example.com/a","raw_content":"Untrusted"}]}"#.utf8)
        precondition((try? call.decode(duplicate)) == nil)
        for service in [tavily,trial] {
            await WebLog.shared.clear()
            await WebLog.shared.setResponse(429)
            do {
                _ = try await Connectors.web(.search,value:query,route:prefs.route(service))
                preconditionFailure("Unexpected success at the rate limit")
            } catch let fault as VeyFault {
                precondition(fault == .native(service.webTrial == true ? "trial_limited" : "web_limited"))
            }
            let (_,attempts)=await WebLog.shared.data()
            precondition(attempts.count == 1)
            precondition(attempts[0].value(forHTTPHeaderField:"Authorization") == (service.webTrial == true ? nil : "Bearer synthetic-online"))
        }
        await WebLog.shared.clear()
        await WebLog.shared.interrupt()
        do {
            _ = try await Connectors.web(.read,value:original,route:prefs.route(trial))
            preconditionFailure("Unexpected success after cancellation")
        } catch is CancellationError {}
        let (_,cancelled)=await WebLog.shared.data()
        precondition(cancelled.count==1)
        await WebLog.shared.clear()
        var legacy = exa
        legacy.baseURL="https://custom.example"
        let previous=try WebRequest(operation:.search,value:query,route:prefs.route(legacy))
        precondition(previous.request.url?.host=="custom.example" && !legacy.supports(.read))
        print("Web source selection, seven individually authorized operations, trial isolation, legacy search and URL-bound reads passed")
    }
}

extension Integration {
    @MainActor static func pendingWebApproval() async throws {
        let app = Session()
        app.running = true
        for i in 0..<20 {
            let first = Decision(name:"web_search",destination:"first",preview:"A")
            let second = Decision(name:"page_read",destination:"second",preview:"B")
            let a = Task { await app.ask(first) }
            for _ in 0..<100 where app.decision?.id != first.id { await Task.yield() }
            precondition(app.decision?.id == first.id)
            if i % 2 == 0 { a.cancel() }
            else { app.resolve(first.id, allowed:false) }
            let outcome = await a.value
            precondition(!outcome && app.decision == nil)
            let b = Task { await app.ask(second) }
            for _ in 0..<100 where app.decision?.id != second.id { await Task.yield() }
            app.resolve(first.id, allowed:true)
            app.resolve(first.id, allowed:false)
            precondition(app.decision?.id == second.id)
            let extra = await app.ask(first)
            precondition(!extra && app.decision?.id == second.id)
            if i % 3 == 0 { app.stop() }
            else { app.resolve(second.id,allowed:true) }
            let allowed = await b.value
            precondition(allowed == (i % 3 != 0) && app.decision == nil)
        }
        print("Twenty delayed cancellation, approval and stale dismissal sequences passed")
    }

    static func researchWebScope() async throws {
        let query = "  查找展览资料。\n\t比较两个日期。\r\n参考链接  "
        let normalized = "查找展览资料。 比较两个日期。 参考链接"
        precondition(WebEvidence.query(query,characters:1000) == normalized)
        let many = String(repeating: "👩‍🔧", count: 1200)
        let clipped = WebEvidence.query(many,characters:1000)
        precondition(clipped.utf8.count <= 4096 && !clipped.contains("�"))
        for html in [" \t \n ", "<script>window.result = 1</script>", "<body><style>p {}</style></body>"] {
            precondition((try? WebEvidence.page(html)) == nil)
        }
        let db = LocalStore(at:URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathExtension("web-plan"),origin:"research")
        let exa = webService("exa"), trial = webService("tavily",trial:true), paid = webService("tavily")
        var chat = Service.preset(.chat,"deepseek")
        chat.stream = false
        chat.useTools = true
        var prefs = Preferences()
        prefs.services = [chat,exa,paid,trial]
        prefs.alwaysAllowReadTools = true
        prefs.enabledTools = true
        prefs.choose(.binding(exa),for:.search)
        prefs.choose(.binding(paid),for:.read)
        let current = Conversation(id:"web-review",title:"Public examples",privateMode:true)
        let value = Message(role:"user",text:query)
        for source in [WebChoice.automatic,.binding(trial),.disabled] {
            prefs.choose(source,for:.research)
            for (search,follow,allowRead,approve) in [(true,false,false,true),(false,true,true,true),
                (true,true,true,false),(true,true,false,true),(true,true,true,true)] {
                var plan = ResearchPlan()
                plan.count = 1
                plan.search = search
                plan.followUpTools = follow
                plan.readLinks = allowRead
                let turn = UserTurn(conversation:current,history:[value],research:true,image:nil,mime:nil,researchPlan:plan)
                let agent = Agent(prefs:prefs,store:db,events:{_ in},allow:{ await WebLog.shared.decide($0,allow:approve) })
                await Fixture.shared.reset(["stop"])
                await WebLog.shared.clear()
                let (packet,_,bench) = try await agent.prepare(turn,routes:[chat])
                let (approvals,requests) = await WebLog.shared.data()
                let permitted = search && source != .disabled
                precondition(approvals.count == (permitted ? 1 : 0))
                precondition(requests.count == (permitted && approve ? 1 : 0))
                if permitted {
                    precondition(approvals.first?.preview == normalized)
                    if approve {
                        let body = try Native.object(requests[0].httpBody!)
                        precondition(body.string("query")==normalized)
                        let expected = source == .automatic ? "api.exa.ai" : "api.tavily.com"
                        precondition(requests[0].url?.host == expected)
                    }
                }
                precondition(packet.objects("messages").last?.string("content").contains("比较两个日期") == true)
                if search && follow {
                    precondition(bench.researchTurn)
                    precondition(bench.searchSource.offered == permitted)
                    precondition(bench.pageSource.offered == allowRead)
                    if allowRead { precondition(bench.pageSource.service == paid) }
                } else { precondition(bench.selected.isEmpty) }
            }
        }
        print("Fifteen multilingual research route and permission combinations passed")
    }
}
