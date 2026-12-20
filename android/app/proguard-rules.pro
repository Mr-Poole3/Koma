# Keep Kotlinx Serialization models
-keepattributes *Annotation*, InnerClasses
-dontnote kotlinx.serialization.AnnotationsKt
-keepclassmembers class kotlinx.serialization.json.** {
    *** Companion;
}
-keepclasseswithmembers class kotlinx.serialization.json.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keep,includedescriptorclasses class com.selfuse.koma.**$$serializer { *; }
-keepclassmembers class com.selfuse.koma.** {
    *** Companion;
}
-keepclasseswithmembers class com.selfuse.koma.** {
    kotlinx.serialization.KSerializer serializer(...);
}

# Keep JavascriptInterface methods
-keepclassmembers class com.selfuse.koma.manga.KomaWebBridge {
    @android.webkit.JavascriptInterface <methods>;
}
-keepclassmembers class com.selfuse.koma.anime.VideoSniffer$SnifferJsBridge {
    @android.webkit.JavascriptInterface <methods>;
}

# Jsoup & Media3
-dontwarn org.jsoup.**
-dontwarn androidx.media3.**
