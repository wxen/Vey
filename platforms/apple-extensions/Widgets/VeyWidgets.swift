// SPDX-License-Identifier: MIT
import SwiftUI
import WidgetKit

@main
struct VeyWidgets: WidgetBundle {
    var body: some Widget {
        VeyHomeWidget()
        VeyLockWidget<OpenShortcut>()
        VeyLockWidget<DraftShortcut>()
        VeyLockWidget<TalkShortcut>()
        VeyLockWidget<SearchShortcut>()
        VeyActivityWidget()
    }
}
