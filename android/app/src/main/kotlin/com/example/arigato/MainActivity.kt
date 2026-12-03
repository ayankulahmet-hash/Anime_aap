package com.example.arigato

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.net.Uri
import android.view.View
import android.webkit.WebChromeClient
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.ByteArrayInputStream

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "arigato_kodik_webview",
            KodikWebViewFactory()
        )
    }
}

private class KodikWebViewFactory : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val params = args as? Map<*, *>
        val url = (params?.get("url") as? String)?.trim().orEmpty()
        return KodikPlatformWebView(context, url)
    }
}

private class KodikPlatformWebView(context: Context, initialUrl: String) : PlatformView {
    private val webView: WebView = WebView(context)

    companion object {
        private val BLOCKED_AD_FRAGMENTS = listOf(
            "doubleclick",
            "googlesyndication",
            "googleadservices",
            "adservice",
            "an.yandex.ru",
            "mc.yandex.ru",
            "1xbet",
            "fonbet",
            "melbet",
            "mostbet",
            "pinup",
            "vulkan",
            "casino",
            "popunder",
            "clickunder",
            "propellerads",
            "exoclick",
            "adsterra",
            "mgid",
            "marketgid",
            "directadvert",
            "traforet",
            "adfox",
            "adriver",
            "videoroll",
            "moevideo",
            "vast",
            "rtb",
            "reklama",
            "teaser"
        )

        private val ALLOWED_NAV_DOMAINS = listOf(
            "kodik.info",
            "kodik.cc",
            "kodik.biz",
            "kodikplayer.com",
            "aniqit.com",
            "anivod.com",
            "kodik-storage.com",
            "kodik-add.com"
        )
    }

    init {
        setupWebView(initialUrl)
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun setupWebView(initialUrl: String) {
        webView.setBackgroundColor(Color.BLACK)
        val settings = webView.settings
        settings.javaScriptEnabled = true
        settings.domStorageEnabled = true
        settings.mediaPlaybackRequiresUserGesture = false
        settings.setSupportMultipleWindows(false)
        settings.javaScriptCanOpenWindowsAutomatically = false
        settings.mixedContentMode = WebSettings.MIXED_CONTENT_COMPATIBILITY_MODE
        settings.useWideViewPort = true
        settings.loadWithOverviewMode = true

        webView.webChromeClient = WebChromeClient()
        webView.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(
                view: WebView?,
                request: WebResourceRequest?
            ): Boolean {
                val url = request?.url?.toString().orEmpty()
                val host = request?.url?.host?.lowercase().orEmpty()
                if (isBlockedAdUrl(url)) return true
                val allowed = ALLOWED_NAV_DOMAINS.any { host == it || host.endsWith(".$it") }
                // Block any top-level popup / external ad redirect
                return !allowed
            }

            override fun shouldInterceptRequest(
                view: WebView?,
                request: WebResourceRequest?
            ): WebResourceResponse? {
                val url = request?.url?.toString().orEmpty()
                if (isBlockedAdUrl(url)) {
                    return WebResourceResponse(
                        "text/plain",
                        "utf-8",
                        204,
                        "No Content",
                        emptyMap(),
                        ByteArrayInputStream(ByteArray(0))
                    )
                }
                return super.shouldInterceptRequest(view, request)
            }
        }

        if (initialUrl.startsWith("https://") || initialUrl.startsWith("http://")) {
            val host = Uri.parse(initialUrl).host?.lowercase().orEmpty()
            val allowed = ALLOWED_NAV_DOMAINS.any { host == it || host.endsWith(".$it") }
            if (allowed && !isBlockedAdUrl(initialUrl)) {
                webView.loadUrl(initialUrl)
            }
        }
    }

    private fun isBlockedAdUrl(url: String): Boolean {
        val lower = url.lowercase()
        return BLOCKED_AD_FRAGMENTS.any { lower.contains(it) }
    }

    override fun getView(): View = webView

    override fun dispose() {
        webView.stopLoading()
        webView.loadUrl("about:blank")
        webView.destroy()
    }
}
