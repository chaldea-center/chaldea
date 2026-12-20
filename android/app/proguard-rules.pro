## Gson rules
# Gson uses generic type information stored in a class file when working with fields. Proguard
# removes such information by default, so configure it to keep all of it.
-keepattributes Signature

# For using GSON @Expose annotation
-keepattributes *Annotation*

# Gson specific classes
-dontwarn sun.misc.**
#-keep class com.google.gson.stream.** { *; }

# Prevent proguard from stripping interface information from TypeAdapter, TypeAdapterFactory,
# JsonSerializer, JsonDeserializer instances (so they can be used in @JsonAdapter)
-keep class * extends com.google.gson.TypeAdapter
-keep class * implements com.google.gson.TypeAdapterFactory
-keep class * implements com.google.gson.JsonSerializer
-keep class * implements com.google.gson.JsonDeserializer

# Prevent R8 from leaving Data object members always null
-keepclassmembers,allowobfuscation class * {
  @com.google.gson.annotations.SerializedName <fields>;
}

# Retain generic signatures of TypeToken and its subclasses with R8 version 3.0 and higher.
-keep,allowobfuscation,allowshrinking class com.google.gson.reflect.TypeToken
-keep,allowobfuscation,allowshrinking class * extends com.google.gson.reflect.TypeToken

## Glance widget callbacks
# Glance instantiates this callback through reflection.
-keepclassmembers class cc.narumi.chaldea.RefreshAction {
  public <init>();
}

## GroMore SDK
-keep class com.bytedance.sdk.openadsdk.** { *; }
-keep class com.pangle.** { *; }
-keep class com.bytedance.gromore.** { *; }
-keep class com.bytedance.tools.** { *; }

-keep class com.bytedance.sdk.openadsdk.activity.** { *; }

-keep class com.bytedance.sdk.openadsdk.TTFileProvider { *; }
-keep class com.bytedance.sdk.openadsdk.multipro.TTMultiProvider { *; }

-keep class com.bytedance.sdk.openadsdk.AdSlot { *; }
-keep class com.bytedance.sdk.openadsdk.TTAdNative { *; }
-keep class com.bytedance.sdk.openadsdk.TTAdSdk { *; }
-keep class com.bytedance.sdk.openadsdk.TTNativeAd { *; }

# Suppress R8 "Missing class" errors for optional ByteDance/Pangle SDK dependencies
-dontwarn com.bytedance.component.sdk.**
-dontwarn com.bytedance.embed_dr.**
-dontwarn com.bytedance.framwork.core.sdkmonitor.**
-dontwarn com.bytedance.keva.**
-dontwarn com.bytedance.JProtect
# The SDK checks for this optional material capture helper before using it.
-dontwarn com.bytedance.msdk.report.plugin.AdnMaterialWindowCopyUtils
-dontwarn com.bytedance.msdk.report.plugin.AdnMaterialWindowCopyUtils$CopyRequest
-dontwarn okhttp3.**

# okio
-dontwarn okio.**
-dontwarn org.apache.commons.**
