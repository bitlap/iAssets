# Room opens the generated WorkManager database by reflection on startup.
-keep class androidx.work.impl.WorkDatabase_Impl {
    <init>();
}
