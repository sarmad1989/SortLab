# Picked up automatically by the Flutter Gradle plugin for release builds.

# Google Mobile Ads pulls in WorkManager, which starts at app launch and creates its Room database
# by reflection (WorkDatabase_Impl via its no-arg constructor). R8 full mode keeps the class but
# strips the constructor, so release builds crashed on open:
#   "Failed to create an instance of androidx.work.impl.WorkDatabase"
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
-keep class androidx.work.** { *; }
-keep class androidx.room.** { *; }
