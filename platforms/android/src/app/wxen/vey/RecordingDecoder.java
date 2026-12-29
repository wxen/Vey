// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.Context;

/** Default APK and Play bundle have no saved-file speech engine. */
final class RecordingDecoder {
    static Recordings.Decoder create(Context app) {return null;}
}
