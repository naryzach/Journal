# Keep annotations, signatures, and line numbers for crash reporting
-keepattributes *Annotation*, InnerClasses, EnclosingMethod, Signature
-keepattributes SourceFile, LineNumberTable
-renamesourcefileattribute SourceFile

# Kotlinx Serialization
-dontnote kotlinx.serialization.**
-keepclassmembers class kotlinx.serialization.json.** { *** Companion; }
-keepclassmembers class * {
    @kotlinx.serialization.Serializable <fields>;
}
-keepclasseswithmembers class com.naryzach.journal.** {
    kotlinx.serialization.KSerializer serializer(...);
}
-keepclassmembers enum com.naryzach.journal.** {
    <fields>;
    public static **[] values();
    public static ** valueOf(java.lang.String);
}

# Room Database
-dontwarn androidx.room.**
-keep class * extends androidx.room.RoomDatabase

# WorkManager
-keep class * extends androidx.work.Worker { *; }
-keep class * extends androidx.work.ListenableWorker { *; }
