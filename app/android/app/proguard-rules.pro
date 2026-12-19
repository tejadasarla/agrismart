# Release build rules for AgriSmart AI.

# LiteRT (TensorFlow Lite) runs the on-phone leaf model. Its native library calls these
# classes by name, so R8 must not remove or rename them. The GPU delegate is optional
# and not bundled, so ignore warnings about it.
-keep class org.tensorflow.lite.** { *; }
-keep class com.google.ai.edge.litert.** { *; }
-dontwarn org.tensorflow.lite.**
-dontwarn com.google.ai.edge.litert.**
