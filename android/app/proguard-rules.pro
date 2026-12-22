# AI build: ONNX Runtime's native code looks up its Java classes by name, so R8 must not rename or strip them
-keep class ai.onnxruntime.** { *; }
-dontwarn ai.onnxruntime.**
