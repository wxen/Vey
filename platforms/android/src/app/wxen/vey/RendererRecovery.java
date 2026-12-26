// SPDX-License-Identifier: MIT
package app.wxen.vey;

/** One main renderer per Activity. Transitions run on the UI thread.
 *  Native worker threads may only read attached() before posting a result. */
final class RendererRecovery {
    private enum Phase { ATTACHED, INTERRUPTED, REOPENING, CLOSED }
    private volatile Phase phase = Phase.ATTACHED;

    boolean attached() {return phase == Phase.ATTACHED;}

    void lost(boolean ownsView, boolean closing, Runnable release, Runnable show) {
        if (!ownsView || !attached()) return;
        phase = closing ? Phase.CLOSED : Phase.INTERRUPTED;
        release.run();
        if (phase == Phase.INTERRUPTED) show.run();
    }

    void reopen(boolean closing, Runnable restart) {
        if (closing || phase != Phase.INTERRUPTED) return;
        phase = Phase.REOPENING;
        restart.run();
    }

    void close(Runnable release) {
        boolean live = attached();
        phase = Phase.CLOSED;
        if (live) release.run();
    }

    static String explanation(String language) {
        switch (language) {
            case "zh": return "对话页面已中断。临时对话、草稿和未保存的回复可能已丢失。重新打开后不会自动重发消息。";
            case "ja": return "チャット画面が停止しました。一時チャット、下書き、未保存の回答は失われた可能性があります。再開してもメッセージは自動送信されません。";
            default: return "The chat view stopped. Temporary chats, drafts and unsaved replies may be lost. Reopening will not resend your message.";
        }
    }

    static String action(String language) {
        switch (language) {
            case "zh": return "重新打开 Vey";
            case "ja": return "Vey を再開";
            default: return "Reopen Vey";
        }
    }
}
