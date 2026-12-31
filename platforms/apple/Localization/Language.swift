import Foundation

enum Language {
    static var code: String {
        let selected = UserDefaults.standard.string(forKey: "vey.locale") ?? "system"
        let value = selected == "system" ? Locale.preferredLanguages.first ?? "en" : selected
        return value.hasPrefix("zh") ? "zh" : value.hasPrefix("ja") ? "ja" : "en"
    }
    static let table: [String: [String]] = {
        var values = [String: [String]]()
        for file in ["Language", "Nearby", "Messaging", "Live", "ShareIn", "Transfer"] {
            guard let url = Bundle.main.url(forResource: file, withExtension: "tsv"),
                let contents = try? String(contentsOf: url, encoding: .utf8)
            else { continue }
            for line in contents.split(whereSeparator: \.isNewline) {
                let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map { String($0) }
                if parts.count == 3 { values[parts[0]] = parts }
            }
        }
        return values
    }()
    static func string(_ english: String) -> String {
        guard let values = table[english] else { return english }
        switch code {
        case "zh": return values[1];
        case "ja": return values[2];
        default: return english
        }
    }
}
func L(_ english: String) -> String { Language.string(english) }
func describe(_ error: Error) -> String {
    if error is CancellationError { return L("Stopped") }
    if let fault = error as? NetworkFault {
        switch fault {
        case .insufficientBalance: return L("The model service reported insufficient credit. Check your balance and billing.")
        case .http(401), .http(403): return L("The service rejected this key. Check the key and its permissions.")
        case .http(402): return L("The service requires payment. Check billing or select another account.")
        case .http(407), .invalidProxy: return L("The proxy could not authenticate. Check the proxy settings.")
        case .contextLimit:
            return L("The provider reported an input context limit. Check the model window and budget, or choose a longer model.")
        case .http(429): return L("The service is rate limited. Try again later or select another model.")
        case .http(let n): return L("The service returned HTTP") + " \(n)."
        case .missingKey: return L("Add a key for this device in Services.")
        case .tooLarge: return L("This file or response exceeds the size limit.")
        case .originMismatch, .redirect:
            return L("The service changed its destination. Check the endpoint before continuing.")
        case .overloaded: return L("The service queue is full. Please try again.")
        default: return L("Check the service URL, network and proxy settings.")
        }
    }
    switch error as? VeyFault {
    case .config: return L("Check the address, model and fields before saving.")
    case .keychain: return L("Unlock your device and try accessing the keychain again.")
    case .database: return L("Could not open local storage. Check available space.")
    case .invalidFile: return L("This file could not be read.")
    case .noProvider, .disabled: return L("Add or enable a service in Settings.")
    case .toolDenied: return L("Tool access declined.")
    case .permission: return L("Grant access in system settings to use this feature.")
    case .native("quota"): return L("The model service has no remaining credit. Check billing or choose another account.")
    case .native("keychain_signature"):
        return L("This build lacks Keychain access. Install a signed copy of Vey.")
    case .native("correction_budget"):
        return L("The correction could not fit alongside the other context. Check the saved notes or shorten your message or attachment.")
    case .native("memory_changed"):
        return L("A note or document changed while preparing this request. Review your sources before sending again.")
    case .native("configured_limit"):
        return L("The configured tool set is too large. Disable some tools or exclude additional connector methods.")
    case .native("sustained_budget"): return L("Sustained thinking budget reached")
    case .native("sustained_timeout"): return L("Sustained thinking time limit reached")
    case .native("sustained_usage"): return L("Sustained thinking paused because usage could not be verified")
    case .native("sustained_resume_limit"): return L("The response reached its continuation limit.")
    case .native("invalid_resume"), .native("invalid_replay"), .native("unavailable_continuation"):
        return L("The provider stopped without a supported continuation.")
    case .native("context_reserve"):
        return L("The window has too little room after the output reserve and tools. Check the model limit and custom output settings.")
    case .native("context_followup"):
        return L("The tool results reached the context limit. This turn stopped without switching models.")
    case .native("context_overflow"):
        return L("This turn exceeds the context budget. Shorten it or increase the limit.")
    case .native(let key) where ["invalid_url", "unsupported_provider", "invalid_model"].contains(key):
        return L("Check the service format, model and API root.")
    case .native("trial_limited"):
        return L("Tavily’s trial is rate limited. No paid key or different provider was used.")
    case .native("web_turn_limit"):
        return L("This message has reached its DeepSeek web limit for this operation.")
    case .native("deepseek_fetch_404"):
        return L("DeepSeek Fetch could not retrieve usable page text (HTTP 404). This response does not establish whether the original page exists.")
    case .native("web_results_filtered"):
        return L("The search service returned entries, but none provided a usable HTTPS link and excerpt.")
    case .native("web_limited"):
        return L("The web service is rate limited. Try again later.")
    case .native("public_web_link"):
        return L("Use a short public HTTPS link without private tokens, a query or a fragment.")
    case .native("research_selection_limit"):
        return L("The selected documents do not fit. Choose fewer documents or increase the context budget.")
    case .native("research_output_limit"):
        return L("Every analysis reached its output limit. Narrow the questions in Research plan or choose a higher limit if available.")
    case .native("model_output_limit"):
        return L("The model reached its output limit before returning an answer. Try a shorter question or a larger output budget.")
    case .native("no_text"):
        return L("The model returned no displayable content. Try a different model or a larger output budget.")
    case .native("responses_required"):
        return L("This model needs the OpenAI Responses API. Change its service format.")
    case .native("responses_tools"):
        return L("Use OpenAI Responses for tools with this model, or turn off tools for this service.")
    case .native("effort_temperature"):
        return L("Remove temperature from the custom parameters for this model and thinking depth.")
    case .native("effort_top_p"):
        return L("Remove top_p from the custom parameters for this model and thinking depth.")
    case .native("effort_logprobs"):
        return L("Remove logprobs and top_logprobs for this model and thinking depth.")
    case .native("unsupported_pro"):
        return L("Remove Pro mode from the reasoning settings for this model.")
    case .native("adaptive_required"):
        return L("This model and effort require adaptive thinking. Remove the thinking override.")
    case .native("unsupported_forced_tool"):
        return L("This model cannot be forced to call a tool. Use automatic tool selection.")
    case .native("conflicting_params"):
        return L("Use one output limit and one thinking control in custom parameters.")
    case .native("effort_top_k"):
        return L("Remove top_k from the custom parameters for this model and thinking depth.")
    case .native("truncated_stream"): return L("The provider returned an incomplete reply.")
    case .native("provider_refused"):
        return L("The provider declined the request.")
    case .native("invalid_output_limit"):
        return L("The output token limit must be a positive integer.")
    case .native("limit"): return L("The tool loop reached its limit.")
    default: break
    }
    let network = error as NSError
    if network.domain == NSURLErrorDomain {
        switch network.code {
        case NSURLErrorCancelled: return L("Stopped")
        case NSURLErrorNetworkConnectionLost:
            return L("Connection lost. The service may have received your request. Check before trying again.")
        case NSURLErrorNotConnectedToInternet:
            return L("No internet connection. Check your network and whether Vey can use wireless data in system settings, especially on first use.")
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
            return L("DNS lookup failed. Check the service address and network settings.")
        case NSURLErrorTimedOut:
            return L("The request timed out. The service may have received it. Check before trying again.")
        case NSURLErrorCannotConnectToHost:
            return L("Could not connect to the host. Check the service address, port and proxy.")
        default: return L("Check the service URL, network and proxy settings.")
        }
    }
    return L("The operation could not finish. Check the service or file and try again.")
}
