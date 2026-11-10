# Release-build shrinker (R8) rules.
#
# WorkManager (pulled in by the Google Mobile Ads SDK) opens a Room database at app start-up via
# androidx.startup. Room instantiates the generated *_Impl class by reflection through its no-arg
# constructor, and R8 (full mode, the AGP 9 default) strips constructors that nothing calls
# directly, so the app died before Flutter started with
# "Failed to create an instance of androidx.work.impl.WorkDatabase" (2026-11-10, build 145).
-keep class * extends androidx.room.RoomDatabase { <init>(); }
