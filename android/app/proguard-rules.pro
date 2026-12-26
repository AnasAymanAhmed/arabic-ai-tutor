-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod
-keepclasseswithmembernames class * {
    native <methods>;
}
-keep class io.flutter.embedding.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class com.yalantis.ucrop.** { *; }
-keep class com.litongjava.llamadart.** { *; }
-dontwarn org.tensorflow.**
