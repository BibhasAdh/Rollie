package com.roll24.data

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Embedded
import androidx.room.Entity
import androidx.room.ForeignKey
import androidx.room.Insert
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Relation
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Transaction
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import kotlinx.coroutines.flow.Flow

const val ROLL_CAPACITY = 24

object RollStatus {
    const val LOADED = "loaded"
    const val DEVELOPING = "developing"
    const val DEVELOPED = "developed"
}

/** Stock and date stamp are written once at load time; the DAO offers no way to update them. */
@Entity(tableName = "rolls")
data class FilmRoll(
    @PrimaryKey val id: String = UUID.randomUUID().toString(),
    val name: String,
    val stockName: String,
    val dateStampEnabled: Boolean,
    val createdAt: Long = System.currentTimeMillis(),
    val completedAt: Long? = null,
    val status: String = RollStatus.LOADED,
) {
    val stock: FilmStock get() = FilmStock.entries.firstOrNull { it.name == stockName } ?: FilmStock.PORTRA_400
    val title: String get() = name.ifEmpty { "Untitled Roll" }
}

@Entity(
    tableName = "exposures",
    primaryKeys = ["rollId", "frameNumber"],
    foreignKeys = [ForeignKey(
        entity = FilmRoll::class,
        parentColumns = ["id"],
        childColumns = ["rollId"],
        onDelete = ForeignKey.CASCADE,
    )],
)
data class FilmExposure(
    val rollId: String,
    val frameNumber: Int,
    val capturedAt: Long,
    val fileName: String,
    val thumbFileName: String,
    val flashFired: Boolean,
)

data class RollWithExposures(
    @Embedded val roll: FilmRoll,
    @Relation(parentColumn = "id", entityColumn = "rollId") val exposures: List<FilmExposure>,
) {
    val sortedExposures: List<FilmExposure> get() = exposures.sortedBy { it.frameNumber }

    val dateRange: String
        get() {
            val format = SimpleDateFormat("d MMM yyyy", Locale.getDefault())
            val times = exposures.map { it.capturedAt }
            val first = format.format(Date(times.minOrNull() ?: roll.createdAt))
            val last = format.format(Date(times.maxOrNull() ?: roll.createdAt))
            return if (first == last) first else "$first – $last"
        }
}

@Dao
abstract class RollDao {
    @Transaction
    @Query("SELECT * FROM rolls ORDER BY createdAt")
    abstract fun observeAll(): Flow<List<RollWithExposures>>

    @Transaction
    @Query("SELECT * FROM rolls WHERE id = :id")
    abstract suspend fun get(id: String): RollWithExposures?

    @Transaction
    @Query("SELECT * FROM rolls WHERE status != 'developed'")
    abstract suspend fun unfinished(): List<RollWithExposures>

    @Query("SELECT COUNT(*) FROM rolls WHERE status != 'developed'")
    abstract suspend fun unfinishedCount(): Int

    @Insert
    abstract suspend fun insertRoll(roll: FilmRoll)

    @Insert
    abstract suspend fun insertExposure(exposure: FilmExposure)

    @Query("UPDATE rolls SET status = 'developing' WHERE id = :id")
    abstract suspend fun markDeveloping(id: String)

    @Query("UPDATE rolls SET status = 'developed', completedAt = :completedAt WHERE id = :id")
    abstract suspend fun markDeveloped(id: String, completedAt: Long)

    @Query("DELETE FROM rolls WHERE id = :id")
    abstract suspend fun delete(id: String)

    /** Only one roll can be in the camera at a time. */
    @Transaction
    open suspend fun loadIfEmpty(roll: FilmRoll) {
        if (unfinishedCount() == 0) insertRoll(roll)
    }
}

@Database(entities = [FilmRoll::class, FilmExposure::class], version = 1, exportSchema = false)
abstract class RollDatabase : RoomDatabase() {
    abstract fun rollDao(): RollDao

    companion object {
        @Volatile private var instance: RollDatabase? = null

        fun get(context: Context): RollDatabase = instance ?: synchronized(this) {
            instance ?: Room.databaseBuilder(context.applicationContext, RollDatabase::class.java, "roll24.db")
                .build()
                .also { instance = it }
        }
    }
}

/** Private on-disk layout: filesDir/rolls/<roll id>/. Invisible to MediaStore. */
object RollStorage {
    const val CONTACT_SHEET = "contact_sheet.jpg"

    fun directory(context: Context, rollId: String) = File(context.filesDir, "rolls/$rollId")
    fun file(context: Context, rollId: String, name: String) = File(directory(context, rollId), name)
    fun delete(context: Context, rollId: String) {
        directory(context, rollId).deleteRecursively()
    }
}
