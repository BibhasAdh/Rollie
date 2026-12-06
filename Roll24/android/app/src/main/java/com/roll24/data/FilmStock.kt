package com.roll24.data

/** One grading operation, mirroring `FilmStep` in the iOS app. */
sealed interface FilmStep {
    /** Outputs at inputs 0, 0.25, 0.5, 0.75 and 1. */
    class ToneCurve(vararg val y: Float) : FilmStep
    class ColorMatrix(val r: FloatArray, val g: FloatArray, val b: FloatArray, val bias: FloatArray) : FilmStep
    class ColorControls(val saturation: Float, val contrast: Float, val brightness: Float) : FilmStep
    class Temperature(val kelvin: Float, val tint: Float) : FilmStep
    class Halation(val threshold: Float, val opacity: Float) : FilmStep
    class SharpenLuminance(val sharpness: Float, val radius: Float) : FilmStep
}

class FilmLook(
    val steps: List<FilmStep>,
    val grainIntensity: Float,
    val vignetteIntensity: Float,
    val vignetteRadius: Float,
)

private fun v(x: Double, y: Double, z: Double) = floatArrayOf(x.toFloat(), y.toFloat(), z.toFloat())

enum class FilmStock(
    val displayName: String,
    val badgeLabel: String,
    val iso: Int,
    val tagline: String,
    val accent: Long,
    val secondary: Long,
) {
    PORTRA_400(
        "Kodak Portra 400", "PORTRA 400", 400,
        "Warm color negative. Creamy highlights, matte shadows, pastel greens and reds.",
        0xFFEDC273, 0xFF7A3866,
    ),
    CINESTILL_800T(
        "CineStill 800T", "CINESTILL 800T", 800,
        "Tungsten night film. Cyan shadows, amber lights and red halation.",
        0xFFDB3338, 0xFF14243D,
    ),
    SUPERIA_400(
        "Fujifilm Superia 400", "SUPERIA 400", 400,
        "Vivid daylight. Punchy greens and magentas with crisp contrast.",
        0xFF1F9E5C, 0xFF0D3D29,
    ),
    ILFORD_HP5(
        "Ilford HP5 Plus 400", "HP5 PLUS 400", 400,
        "Classic black & white. Deep tonal range and honest silver grain.",
        0xFFE0E0DB, 0xFF242426,
    ),
    KODAK_GOLD_200(
        "Kodak Gold 200", "GOLD 200", 200,
        "Sunny vintage. Golden-amber cast and 90s disposable contrast.",
        0xFFFAB814, 0xFF8C1A14,
    );

    val edgePrint: String get() = displayName.uppercase()

    val look: FilmLook
        get() = when (this) {
            PORTRA_400 -> FilmLook(
                listOf(
                    FilmStep.ToneCurve(0.04f, 0.27f, 0.53f, 0.78f, 0.96f),
                    FilmStep.ColorMatrix(v(1.05, 0.02, 0.0), v(0.0, 1.01, 0.01), v(0.0, 0.0, 0.93), v(0.015, 0.008, -0.010)),
                    FilmStep.ColorControls(0.92f, 0.96f, 0.01f),
                    FilmStep.Temperature(6100f, 0f),
                ),
                grainIntensity = 0.035f, vignetteIntensity = 0.25f, vignetteRadius = 1.8f,
            )
            CINESTILL_800T -> FilmLook(
                listOf(
                    FilmStep.ToneCurve(0.02f, 0.23f, 0.51f, 0.80f, 0.98f),
                    FilmStep.Temperature(4600f, -6f),
                    FilmStep.ColorMatrix(v(1.02, 0.0, 0.0), v(0.0, 1.02, 0.03), v(0.0, 0.02, 1.08), v(-0.01, 0.005, 0.025)),
                    FilmStep.Halation(0.85f, 0.55f),
                    FilmStep.ColorControls(1.08f, 1.12f, 0f),
                ),
                grainIntensity = 0.055f, vignetteIntensity = 0.40f, vignetteRadius = 1.6f,
            )
            SUPERIA_400 -> FilmLook(
                listOf(
                    FilmStep.ToneCurve(0.01f, 0.22f, 0.51f, 0.79f, 0.99f),
                    FilmStep.ColorMatrix(v(1.03, 0.0, 0.02), v(0.0, 1.07, 0.02), v(0.02, 0.01, 1.04), v(0.008, -0.006, 0.012)),
                    FilmStep.ColorControls(1.16f, 1.10f, 0f),
                ),
                grainIntensity = 0.045f, vignetteIntensity = 0.30f, vignetteRadius = 1.7f,
            )
            ILFORD_HP5 -> FilmLook(
                listOf(
                    FilmStep.ColorMatrix(v(0.42, 0.46, 0.12), v(0.42, 0.46, 0.12), v(0.42, 0.46, 0.12), v(0.0, 0.0, 0.0)),
                    FilmStep.ToneCurve(0.03f, 0.21f, 0.52f, 0.81f, 0.97f),
                    FilmStep.SharpenLuminance(0.45f, 1.5f),
                    FilmStep.ColorControls(0f, 1.22f, 0f),
                ),
                grainIntensity = 0.075f, vignetteIntensity = 0.45f, vignetteRadius = 1.5f,
            )
            KODAK_GOLD_200 -> FilmLook(
                listOf(
                    FilmStep.ToneCurve(0.03f, 0.25f, 0.54f, 0.80f, 0.96f),
                    FilmStep.Temperature(6600f, 8f),
                    FilmStep.ColorMatrix(v(1.08, 0.03, 0.0), v(0.02, 1.03, 0.0), v(0.0, 0.0, 0.86), v(0.020, 0.012, -0.015)),
                    FilmStep.ColorControls(1.14f, 1.06f, 0f),
                ),
                grainIntensity = 0.050f, vignetteIntensity = 0.50f, vignetteRadius = 1.4f,
            )
        }
}
