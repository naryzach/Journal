package com.naryzach.journal.data.db

import android.content.Context
import androidx.room.Database
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.migration.Migration
import androidx.sqlite.db.SupportSQLiteDatabase

@Database(
    entities = [
        JournalEntity::class, EntryEntity::class, EntryTagEntity::class,
        AttachmentEntity::class, TemplateEntity::class,
        HabitEntity::class, HabitRecordEntity::class,
    ],
    version = 2,
    exportSchema = true,
)
abstract class AppDatabase : RoomDatabase() {
    abstract fun journalDao(): JournalDao
    abstract fun entryDao(): EntryDao
    abstract fun tagDao(): TagDao
    abstract fun attachmentDao(): AttachmentDao
    abstract fun templateDao(): TemplateDao
    abstract fun habitDao(): HabitDao

    companion object {
        val MIGRATION_1_2 = object : Migration(1, 2) {
            override fun migrate(db: SupportSQLiteDatabase) {
                db.execSQL(
                    """
                    CREATE TABLE IF NOT EXISTS `habits` (
                        `id` TEXT NOT NULL,
                        `name` TEXT NOT NULL,
                        `description` TEXT NOT NULL,
                        `color` INTEGER NOT NULL,
                        `icon` TEXT NOT NULL,
                        `type` INTEGER NOT NULL,
                        `targetValue` REAL NOT NULL,
                        `unit` TEXT NOT NULL,
                        `frequencyType` INTEGER NOT NULL,
                        `daysOfWeek` INTEGER NOT NULL,
                        `targetDaysPerWeek` INTEGER NOT NULL,
                        `reminderTime` TEXT,
                        `archived` INTEGER NOT NULL,
                        `sortOrder` INTEGER NOT NULL,
                        `createdAt` INTEGER NOT NULL,
                        PRIMARY KEY(`id`)
                    )
                    """.trimIndent()
                )
                db.execSQL("CREATE INDEX IF NOT EXISTS `index_habits_sortOrder` ON `habits` (`sortOrder`)")
                db.execSQL("CREATE INDEX IF NOT EXISTS `index_habits_archived` ON `habits` (`archived`)")

                db.execSQL(
                    """
                    CREATE TABLE IF NOT EXISTS `habit_records` (
                        `habitId` TEXT NOT NULL,
                        `dayEpoch` INTEGER NOT NULL,
                        `value` REAL NOT NULL,
                        `completed` INTEGER NOT NULL,
                        `notes` TEXT NOT NULL,
                        `updatedAt` INTEGER NOT NULL,
                        PRIMARY KEY(`habitId`, `dayEpoch`),
                        FOREIGN KEY(`habitId`) REFERENCES `habits`(`id`) ON UPDATE NO ACTION ON DELETE CASCADE
                    )
                    """.trimIndent()
                )
                db.execSQL("CREATE INDEX IF NOT EXISTS `index_habit_records_dayEpoch` ON `habit_records` (`dayEpoch`)")
                db.execSQL("CREATE INDEX IF NOT EXISTS `index_habit_records_habitId` ON `habit_records` (`habitId`)")
            }
        }

        fun build(context: Context): AppDatabase =
            Room.databaseBuilder(context.applicationContext, AppDatabase::class.java, "journal.db")
                .addMigrations(MIGRATION_1_2)
                .build()
    }
}

