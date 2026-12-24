# SPDX-License-Identifier: MIT
import argparse
import asyncio
import logging
import os
from pathlib import Path

from .audio import SpeechGate
from .engines import Endpoint, LocalEngines
from .server import application, serve


def main():
    parser = argparse.ArgumentParser(description="Local audio-only Vey bridge")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=9443)
    parser.add_argument("--cert", required=True, type=Path)
    parser.add_argument("--key", required=True, type=Path)
    parser.add_argument("--language", choices=["auto", "en", "ja", "zh"], default="auto")
    parser.add_argument(
        "--dictation-only",
        action="store_true",
        help="Accept short recorded Apple clips and expose no chat or synthesis path",
    )
    parser.add_argument("--decoder", type=Path, help="Path to the compiled macOS M4A decoder")
    parser.add_argument("--model")
    parser.add_argument("--speech-model")
    parser.add_argument("--voice")
    options = parser.parse_args()
    if not 1 <= options.port <= 65535:
        parser.error("Choose a TCP port from 1 through 65535")
    # Avoid printing a failed upstream response, TLS path or credential.
    logging.getLogger("aiohttp.server").disabled = True
    try:

        def locate(stage, default):
            return Endpoint(
                os.environ.get("VEY_" + stage + "_URL", default),
                os.environ.get("VEY_" + stage + "_TOKEN", ""),
            )

        token = os.environ.get("VEY_BRIDGE_TOKEN", "")
        recognition = locate("WHISPER", "http://127.0.0.1:8080/inference")
        if not token or token == recognition.token:
            raise ValueError("Choose an independent VEY_BRIDGE_TOKEN")
        if options.dictation_only:
            from .dictation import application as recorded
            from .dictation import recognize_speech

            if not options.decoder:
                parser.error("Supply --decoder for recorded M4A input")

            async def transcription(pcm):
                return await recognize_speech(pcm, recognition, options.language)

            app = recorded(token, transcription, options.decoder)
        else:
            if not all((options.model, options.speech_model, options.voice)):
                parser.error("Specify a chat model, speech model and voice")
            engines = LocalEngines(
                recognition,
                locate("CHAT", "http://127.0.0.1:8081/v1/chat/completions"),
                locate("SPEECH", "http://127.0.0.1:8082/v1/audio/speech"),
                options.model,
                options.speech_model,
                options.voice,
                options.language,
            )
            if token in (engines.chat.token, engines.speech.token):
                raise ValueError("Choose an independent VEY_BRIDGE_TOKEN")
            app = application(token, "vey-local", engines, SpeechGate)
        asyncio.run(
            serve(
                app,
                options.host,
                options.port,
                options.cert,
                options.key,
                cancel_disconnected=options.dictation_only,
            )
        )
    except KeyboardInterrupt:
        pass
    except (ValueError, OSError, RuntimeError):
        parser.exit(
            1,
            "Could not start. Check loopback URLs, model names, independent token, port and TLS files.\n",
        )


if __name__ == "__main__":
    main()
