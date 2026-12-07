# The libraries used here ship their own consumer rules (OkHttp, Media3, Coil, kotlinx).
# kxml2 is compileOnly in :core; Android provides org.xmlpull at runtime.
-dontwarn org.kxml2.**
