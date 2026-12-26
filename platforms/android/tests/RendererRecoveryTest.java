// SPDX-License-Identifier: MIT
package app.wxen.vey;

import java.util.HashSet;
import java.util.Set;

/** Pure lifecycle decisions. No WebView, application data, device or network. */
public final class RendererRecoveryTest {
    private static int checks;
    private static void check(boolean ok) {
        checks++;
        if (!ok) throw new AssertionError("renderer state check " + checks);
    }
    private static final class Host {
        final RendererRecovery state = new RendererRecovery();
        int released, fallback, reopened, posted;
        void deliver() {if (state.attached()) posted++;}
        void dispose() {
            check(!state.attached());
            released++;
            // A late native completion can outlive the view that started it.
            deliver();
        }
        void show() {check(released == 1);fallback++;}
        void lost(boolean ours,boolean closing) {state.lost(ours,closing,this::dispose,this::show);}
        void reopen(boolean closing) {state.reopen(closing,() -> reopened++);}
        void close() {state.close(this::dispose);}
    }

    public static void main(String[] args) {
        Host active = new Host();
        active.reopen(false);
        active.lost(false,false);
        check(active.state.attached() && active.released == 0 && active.reopened == 0);
        active.deliver();
        active.lost(true,false);
        active.lost(true,false);
        active.deliver();
        check(active.posted == 1 && active.released == 1 && active.fallback == 1);
        check(active.reopened == 0);
        active.reopen(true);
        check(active.reopened == 0);
        active.reopen(false);
        active.reopen(false);
        active.lost(true,false);
        active.close();
        active.close();
        active.reopen(false);
        check(active.released == 1 && active.fallback == 1 && active.reopened == 1);
        for (boolean closingFirst : new boolean[]{false,true}) {
            Host closing = new Host();
            if (closingFirst) closing.close();
            closing.lost(true,true);
            closing.reopen(false);
            closing.close();
            closing.deliver();
            check(closing.released == 1 && closing.reopened == 0 && closing.fallback == 0 && closing.posted == 0);
        }
        Host synchronousClose = new Host();
        synchronousClose.state.lost(true,false,()->{
            synchronousClose.dispose();
            synchronousClose.close();
        },synchronousClose::show);
        check(synchronousClose.released == 1 && synchronousClose.fallback == 0);
        Host dismissed = new Host();
        dismissed.lost(true,false);
        dismissed.close();
        dismissed.reopen(false);
        check(dismissed.fallback == 1 && dismissed.released == 1 && dismissed.reopened == 0);
        Set<String> labels = new HashSet<>(),messages = new HashSet<>();
        for (String lang : new String[]{"en","zh","ja"}) {
            labels.add(RendererRecovery.action(lang));
            messages.add(RendererRecovery.explanation(lang));
        }
        check(labels.size() == 3 && messages.size() == 3);
        check(RendererRecovery.action("unknown").equals(RendererRecovery.action("en")));
        System.out.println("Renderer interruption, late delivery, teardown, user restart and localization passed " + checks + " checks.");
    }
}
