package com.lifepilot.lifepilot_finance

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.speech.RecognitionSupport
import android.speech.RecognitionSupportCallback
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/**
 * The app's one piece of native code, and it exists to answer one
 * question honestly: **does speech recognition on this phone actually
 * stay on this phone?**
 *
 * ## Why the plugin cannot answer it
 *
 * `speech_to_text` asks for on-device recognition and reports whether
 * listening worked. It does not expose
 * `SpeechRecognizer.isOnDeviceRecognitionAvailable`, and its `locales()`
 * returns on-device languages only on API 33 and the cloud list below
 * that — with no flag saying which you got. So a Dart caller cannot tell
 * *this phone has a Kiswahili pack* from *Google's servers know
 * Kiswahili*, and those have opposite privacy meanings.
 *
 * The field this replaces returned `hasPermission && isAvailable` and was
 * named `isOnDevice`, which is how a claim nobody had measured came to be
 * shown to users. §2 of the on-device directive forbids exactly that, so
 * the answer is read from the platform here rather than inferred there.
 *
 * ## What it does not do
 *
 * It does not recognise anything and it never touches the microphone.
 * Recognition stays in the plugin; this reports capability, which is why
 * it can run before permission is granted and return a partial answer.
 */
class MainActivity : FlutterActivity() {

    private companion object {
        const val CHANNEL = "com.lifepilot.lifepilot_finance/speech_capability"

        /** `createOnDeviceSpeechRecognizer` exists from here. */
        const val ON_DEVICE_RECOGNISER = Build.VERSION_CODES.S

        /** `checkRecognitionSupport` — the installed-pack list — from here. */
        const val ENUMERABLE_LANGUAGES = Build.VERSION_CODES.TIRAMISU
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "probe" -> probe(result)
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Reports what this device can do, without claiming anything it has
     * not been told.
     *
     * `enumerable` is the field that keeps the rest honest: false means
     * *the platform would not list its packs*, and a caller must then
     * treat every language as unknown rather than as absent. Android 12
     * has a genuine on-device recogniser and no way to ask it what it
     * knows, and pretending otherwise in either direction would be a lie
     * about somebody's language.
     */
    private fun probe(result: MethodChannel.Result) {
        val sdk = Build.VERSION.SDK_INT

        val onDevice =
            sdk >= ON_DEVICE_RECOGNISER &&
                SpeechRecognizer.isOnDeviceRecognitionAvailable(this)

        val mayEnumerate =
            sdk >= ENUMERABLE_LANGUAGES &&
                onDevice &&
                ContextCompat.checkSelfPermission(
                    this,
                    Manifest.permission.RECORD_AUDIO,
                ) == PackageManager.PERMISSION_GRANTED

        if (!mayEnumerate) {
            reply(result, sdk, onDevice, enumerable = false, languages = emptyList())
            return
        }

        enumerate(result, sdk, onDevice)
    }

    /**
     * Asks the on-device recogniser which language packs are installed.
     *
     * Asynchronous, through a callback that may fire on any thread and —
     * on some builds — may not fire at all. Both are handled: the reply
     * is marshalled onto the main thread because that is where Flutter
     * requires it, and [replied] makes a second callback a no-op rather
     * than a crash, which is the same shape `queue.touch` uses for a late
     * heartbeat landing after a job settled.
     *
     * A failure here is not a failure of the feature. It means the list
     * is unknown, which is a state the Dart side already has a value for.
     */
    private fun enumerate(result: MethodChannel.Result, sdk: Int, onDevice: Boolean) {
        val recognizer = SpeechRecognizer.createOnDeviceSpeechRecognizer(this)
        val replied = java.util.concurrent.atomic.AtomicBoolean(false)

        fun answer(enumerable: Boolean, languages: List<String>) {
            if (!replied.compareAndSet(false, true)) return
            Handler(Looper.getMainLooper()).post {
                recognizer.destroy()
                reply(result, sdk, onDevice, enumerable, languages)
            }
        }

        try {
            recognizer.checkRecognitionSupport(
                Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH),
                Executors.newSingleThreadExecutor(),
                object : RecognitionSupportCallback {
                    override fun onSupportResult(recognitionSupport: RecognitionSupport) {
                        answer(true, recognitionSupport.supportedOnDeviceLanguages.toList())
                    }

                    override fun onError(error: Int) {
                        answer(false, emptyList())
                    }
                },
            )
        } catch (error: Exception) {
            answer(false, emptyList())
        }
    }

    private fun reply(
        result: MethodChannel.Result,
        sdk: Int,
        onDevice: Boolean,
        enumerable: Boolean,
        languages: List<String>,
    ) {
        result.success(
            mapOf(
                "platformVersion" to sdk,
                "onDevice" to onDevice,
                "enumerable" to enumerable,
                "languages" to languages,
            ),
        )
    }
}
