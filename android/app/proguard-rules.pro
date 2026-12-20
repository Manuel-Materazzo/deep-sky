# Deep Sky R8 / ProGuard keep rules (`ADR-0015`, `S5b-AND-02`).
#
# AGP 9.x runs R8 in full mode. `androidx.room:room-runtime:2.6.1` (pulled in
# transitively by `androidx.work:work-runtime-ktx:2.10.0`) only ships
# `-keep class * extends androidx.room.RoomDatabase` without keeping `<init>()`.
# Room instantiates `androidx.work.impl.WorkDatabase_Impl` reflectively during
# `WorkManagerInitializer`, throwing `NoSuchMethodException` at startup if the
# zero-argument constructor is stripped.
-keep class * extends androidx.room.RoomDatabase {
    <init>();
}

# Keep WorkManager workers and input mergers instantiated reflectively by
# `WorkerFactory` / `InputMergerFactory` under R8 full mode.
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}

-keep class * extends androidx.work.InputMerger {
    <init>();
}

-keep class com.vectevo.deep_sky.platform.widget.BackgroundWidgetSyncWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
    public androidx.work.ListenableWorker$Result doWork();
    public androidx.work.ForegroundInfo getForegroundInfo();
}
