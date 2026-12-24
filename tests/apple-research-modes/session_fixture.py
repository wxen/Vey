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
    let store = LocalStore(at: URL(fileURLWithPath: CommandLine.arguments[1] + ".approval"), origin: "review")
    var current = Conversation(title: "")
    var messages = [Message]()
    var draft = "Offline fixture"
    var attachment: Attachment?
    var running = false
    var preparing = false
    var error: String?
    var delivery: DeliveryReview?
    var token = uuid()
    var originalSelection: String?
    var lastPlan: ResearchPlan?
    init() { prefs = Preferences() }
    func resetTurn() { token = uuid() }
    func stopVoice() {}
    func stop() {}
    func scheduleSave() {}
    func fail(_ error: Error) { self.error = describe(error) }
    func persist(_ entry: Conversation) async {}
'''+section('    var mode = Composition.chat','    var researchReviews')+section('    var chatPreferences:','    let voiceBoundary')+section('    var maySend: Bool','    init()')+section('    func chooseModel(','    func accept(')+section('    func send(approved:','        let visible = messages')+'''
        _ = (runID, thread, snapshot)
        lastPlan = selectedPlan
    }
}
'''
Path(sys.argv[1]).write_text(code, encoding='utf-8')
