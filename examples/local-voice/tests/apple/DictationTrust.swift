// SPDX-License-Identifier: MIT
// The test builder appends these extensions to a scratch copy of Wire.swift
// because its production URLSessionDataDelegate is file-private. Keep response
// limits, redirects, transfer cancellation and error mapping on the real path.
extension Wire {
    typealias Traffic = MemoryTraffic
}

extension Transfer {
    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard let verifier = LoopbackWire.trust else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        verifier.urlSession(session, didReceive: challenge, completionHandler: completionHandler)
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard let verifier = LoopbackWire.trust else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        verifier.urlSession(session, task: task, didReceive: challenge, completionHandler: completionHandler)
    }
}
