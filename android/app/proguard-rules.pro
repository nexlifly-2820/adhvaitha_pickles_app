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
