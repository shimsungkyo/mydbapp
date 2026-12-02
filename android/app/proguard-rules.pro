# Flutter Play Store Split / Deferred Components
-dontwarn com.google.android.play.core.**

# WorkManager & Room Database (fixes: Failed to create an instance of androidx.work.impl.WorkDatabase)
-keep class * extends androidx.room.RoomDatabase {
    <init>();
}
-keep class androidx.work.impl.WorkDatabase
-keep class androidx.work.impl.WorkDatabase_Impl {
    <init>();
}
