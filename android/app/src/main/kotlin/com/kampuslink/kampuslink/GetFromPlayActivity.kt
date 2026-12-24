package com.kampuslink.kampuslink

import android.app.Activity
import android.content.Intent
import android.graphics.Color
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.net.Uri
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/**
 * Shown instead of a crash when the app was shared as an incomplete copy (only the base APK, without the part that
 * holds libflutter.so). Google's old Play Core "missing splits" check is deprecated and does not work with apps
 * targeting Android 14+, so MainActivity opens this screen when Flutter itself cannot be loaded.
 *
 * No Flutter, no app resources: the language and screen-density parts can be missing too, so every text, colour and
 * size is written here. Arabic / French: NEEDS NATIVE CHECK.
 */
class GetFromPlayActivity : Activity() {
    private class Texts(val title: String, val body: String, val button: String)

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        @Suppress("DEPRECATION")
        val lang = resources.configuration.locale?.language ?: "ar"
        val t = when (lang) {
            "fr" -> Texts(
                "Installe Fhemt depuis Google Play",
                "Cette copie de l'application est incomplète. Installe Fhemt depuis Google Play : c'est gratuit.",
                "Ouvrir Google Play",
            )
            "en" -> Texts(
                "Please install Fhemt from Google Play",
                "This copy of the app is incomplete. Install Fhemt from Google Play: it is free.",
                "Open Google Play",
            )
            else -> Texts(
                "ثبّت فهمت من Google Play",
                "هذه النسخة من التطبيق ناقصة. ثبّت فهمت من Google Play، وهو مجاني.",
                "افتح Google Play",
            )
        }
        val d = resources.displayMetrics.density
        fun dp(v: Int) = (v * d).toInt()

        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.WHITE)
            setPadding(dp(28), dp(48), dp(28), dp(48))
            layoutDirection = if (lang == "fr" || lang == "en") View.LAYOUT_DIRECTION_LTR else View.LAYOUT_DIRECTION_RTL
        }
        box.addView(TextView(this).apply {
            text = t.title
            textSize = 22f
            gravity = Gravity.CENTER
            setTypeface(typeface, Typeface.BOLD)
            setTextColor(Color.parseColor("#1B1B1F"))
        })
        box.addView(TextView(this).apply {
            text = t.body
            textSize = 16f
            gravity = Gravity.CENTER
            setTextColor(Color.parseColor("#44464F"))
            setPadding(0, dp(12), 0, dp(24))
        })
        box.addView(
            Button(this).apply {
                text = t.button
                textSize = 16f
                isAllCaps = false
                setTextColor(Color.parseColor("#1B1B1F"))
                background = GradientDrawable().apply {
                    setColor(Color.parseColor("#FFB703"))
                    cornerRadius = dp(14).toFloat()
                }
                setPadding(dp(24), dp(12), dp(24), dp(12))
                setOnClickListener { openPlay() }
            },
            LinearLayout.LayoutParams(ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT),
        )
        setContentView(box)
    }

    private fun openPlay() {
        for (url in listOf("market://details?id=$packageName", "https://play.google.com/store/apps/details?id=$packageName")) {
            try {
                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                return
            } catch (_: Exception) {
                // no Play Store (or no browser) on this phone: try the next one
            }
        }
    }
}
