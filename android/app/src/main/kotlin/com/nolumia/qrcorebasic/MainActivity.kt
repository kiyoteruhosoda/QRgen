package com.nolumia.qrcorebasic

import io.flutter.embedding.android.FlutterActivity

class MainActivity : FlutterActivity() {
    /** Repairs a keyboard height left behind by the engine (see ImeInsetsRefresh). */
    private var imeInsetsRefresh: ImeInsetsRefresh? = null

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus) return
        // Installed at the first focus, once the Flutter view exists. Back from
        // home or recent apps, a keyboard animation cut short by going to the
        // background may have left a stale height behind.
        val refresh = imeInsetsRefresh ?: ImeInsetsRefresh.install(this)?.also { imeInsetsRefresh = it }
        refresh?.refresh("window_focus")
    }
}