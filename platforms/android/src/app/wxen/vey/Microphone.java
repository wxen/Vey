// SPDX-License-Identifier: MIT
package app.wxen.vey;

import java.util.concurrent.atomic.AtomicReference;

/** Process-wide exclusion across the system recognizer, local capture and Activity recreation. */
final class Microphone {
    private static final AtomicReference<Object> owner=new AtomicReference<>();
    static boolean claim(Object token) {return owner.compareAndSet(null,token);}
    static void release(Object token) {owner.compareAndSet(token,null);}
}
