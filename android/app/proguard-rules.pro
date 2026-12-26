-keepclassmembers class * {
    @android.webkit.JavascriptInterface <methods>;
}
-keepattributes JavascriptInterface
-keepattributes *Annotation*
-keep class com.razorpay.** {*;}
-dontwarn com.razorpay.**
-keepclasseswithmembers class * {
    public void onPayment*(...);
}
# Razorpay refers to these annotation classes, which are not shipped with it.
# Without these two lines a release build can stop with "Missing classes detected while running R8".
-dontwarn proguard.annotation.Keep
-dontwarn proguard.annotation.KeepClassMembers

# flutter_local_notifications keeps scheduled reminders with Gson. In release builds R8 strips the
# generic type info Gson needs, which crashed the app at phone start-up ("Missing type parameter").
-keepattributes Signature
-keep class com.dexterous.** { *; }
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keep class com.google.gson.** { *; }
-dontwarn com.google.gson.**
