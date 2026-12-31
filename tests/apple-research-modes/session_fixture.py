# SPDX-License-Identifier: MIT
"""Compile the production approval and turn preparation logic without persistence or devices."""
import sys
from pathlib import Path
src=Path('platforms/apple/App/Session.swift').read_text()
def section(x,y):
    return src[src.index(x):src.index(y,src.index(x))]
code=section('import Foundation','    var incomingTransfer:')+'''    var panel: Panel?
    var notebookRevision = 0
    var reviewingLibrary: String?
    var navigationPending = false
    var changingChat = false
    var composerEpoch = uuid()
    var fileTicket = uuid()
    let store = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1] + ".approval"), origin: "review")
    var current = Conversation(title: "")
    var messages = [Message]()
    var editorRevision: UInt64 = 0
'''+section('    var draftChangedBeforeSend = false', '    // A text-input callback')+'''
    var attachment: Attachment?
    var running = false
    var preparing = false
    var error: String?
    var delivery: DeliveryReview?
    var token = uuid()
    var originalSelection: String?
    var previousTools: ToolContinuity.Bound?
    var lastPlan: ResearchPlan?
    var lastCorrection: ReplyCorrection?
    init() { prefs = Preferences(); draft = "Offline fixture" }
    func resetTurn() { token = uuid(); pendingPrompt = nil; draftChangedBeforeSend = false }
    var decision: Decision?
    var pendingPrompt: PendingPrompt?
    var conversations = [Conversation]()
'''+section('    private(set) var responseDataAt:', '    var notices =')+'''    let streamed = ReplyStream()
    var response = ""
    var run: Task<Void, Never>?
    private var resume: CheckedContinuation<Bool, Never>?
    func scheduleSave() {}
    func fail(_ error: Error) { self.error = describe(error) }
    func persist(_ entry: Conversation) async {}
    var inspector = [String]()
    var notebookCounts = (memory: 0, documents: 0)
'''+section('    func record(_ text: String) {','    private func resetTurn()')+section('    var mode = Composition.chat','    var researchReviews')+section('    var chatPreferences:','    init()')+section('    func chooseModel(','    func accept(')+section('    private func appendPrompt(','        let visible = messages')+'''
        _ = (runID, thread, snapshot, verifyBackup)
        lastPlan = selectedPlan
        lastCorrection = correction
    }
}

// The real session owns its stopVoice() implementation. Model only the
// device boundary so tests can see whether the observer revoked a capture.
@MainActor final class VoiceBoundary {
    var dictating = false
    private(set) var revocations = 0
    func revoke() {
        revocations += 1
        dictating = false
    }
}

// Isolate the UI preference observer from all speech synthesis devices.
@MainActor final class VoiceReader {
    static let shared = VoiceReader()
    private(set) var stops = 0
    private(set) var automaticStops = 0
    func stop() { stops += 1 }
    func stopAutomatic() { automaticStops += 1 }
}
'''
code+="\nextension Session {\n"+section("    struct NavigationSource:", "    struct Departure:")+section("    var navigationSource:", "    private func canPark(")+"}\n"
organization=Path("platforms/apple/App/Organization.swift").read_text()
a=organization.index("    func maintain(")
b=organization.index("    // Only committed conversations",a)
code+="\nextension Session {\n"+organization[a:b]+"}\n"
Path(sys.argv[1]).write_text(code, encoding='utf-8')
