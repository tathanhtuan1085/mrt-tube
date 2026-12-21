package com.adfree.adfree_tube

import android.app.Application
import android.content.Context

class App : Application() {
    override fun attachBaseContext(base: Context) {
        super.attachBaseContext(base)
        AudioFocus.install(this) // phải trước khi có ai dùng AudioManager
    }
}
