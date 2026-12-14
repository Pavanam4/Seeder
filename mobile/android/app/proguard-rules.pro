# MLKit Barcode Scanning (fixes NullPointerException in zzg.zzb / MlKitContext on release builds)
-keep class com.google.mlkit.** { *; }
-keep interface com.google.mlkit.** { *; }
-dontwarn com.google.mlkit.**

-keep class com.google.android.gms.internal.mlkit_vision_barcode.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_barcode_bundled.** { *; }
-keep class com.google.android.gms.internal.mlkit_vision_common.** { *; }
-keep class com.google.android.gms.internal.mlkit_common.** { *; }
-keep class com.google.android.libraries.barhopper.** { *; }

# Keep Firebase / MLKit ComponentRegistrar implementations instantiated reflectively
-keep class * implements com.google.firebase.components.ComponentRegistrar { *; }

# mobile_scanner & CameraX
-keep class dev.steenbakker.mobile_scanner.** { *; }
-keep class androidx.camera.** { *; }
