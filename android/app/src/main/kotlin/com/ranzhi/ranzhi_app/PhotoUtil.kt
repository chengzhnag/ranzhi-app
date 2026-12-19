package com.ranzhi.ranzhi_app

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import java.io.File
import java.io.FileOutputStream
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * 照片像素处理共用工具（时光记）：
 *  - 按 EXIF 方向把照片转正（系统选图导入的老照片常带方向标记）；
 *  - 解码时按 inSampleSize 采样，限制最大边长，避免一次性吃满内存；
 *  - 输出统一为 JPEG，先写临时文件再改名，避免写一半损坏原图。
 */
object PhotoUtil {
    /** 把 EXIF 方向标记换成对应的变换矩阵；方向正常时返回 null。 */
    private fun exifMatrix(path: String): Matrix? {
        val orientation = try {
            ExifInterface(path).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL,
            )
        } catch (_: Exception) {
            ExifInterface.ORIENTATION_NORMAL
        }
        val m = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> m.setScale(-1f, 1f)
            ExifInterface.ORIENTATION_ROTATE_180 -> m.setRotate(180f)
            ExifInterface.ORIENTATION_FLIP_VERTICAL -> {
                m.setRotate(180f)
                m.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_TRANSPOSE -> {
                m.setRotate(90f)
                m.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_90 -> m.setRotate(90f)
            ExifInterface.ORIENTATION_TRANSVERSE -> {
                m.setRotate(-90f)
                m.postScale(-1f, 1f)
            }
            ExifInterface.ORIENTATION_ROTATE_270 -> m.setRotate(-90f)
        }
        return if (m.isIdentity) null else m
    }

    /**
     * 解码照片并按 EXIF 方向转正；[maxDim] 大于 0 时把最长边限制在内。
     * 读不出来（空文件、不支持的格式）返回 null。
     */
    fun loadOriented(path: String, maxDim: Int?): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        val maxSide = max(bounds.outWidth, bounds.outHeight)
        var sample = 1
        if (maxDim != null && maxDim > 0) {
            while (maxSide / (sample * 2) >= maxDim) sample *= 2
        }
        val opts = BitmapFactory.Options().apply { inSampleSize = sample }
        val raw = BitmapFactory.decodeFile(path, opts) ?: return null

        val matrix = exifMatrix(path)
        var bmp: Bitmap = if (matrix != null) {
            Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, matrix, true)
        } else {
            raw
        }
        if (bmp !== raw) raw.recycle()

        if (maxDim != null && maxDim > 0) {
            val scale = min(1f, maxDim.toFloat() / max(bmp.width, bmp.height))
            if (scale < 1f) {
                val scaled = Bitmap.createScaledBitmap(
                    bmp,
                    (bmp.width * scale).roundToInt().coerceAtLeast(1),
                    (bmp.height * scale).roundToInt().coerceAtLeast(1),
                    true,
                )
                if (scaled !== bmp) bmp.recycle()
                bmp = scaled
            }
        }
        return bmp
    }

    /** 原子写 JPEG：先写 .tmp 再改名替换。失败抛异常。 */
    fun saveJpeg(bitmap: Bitmap, dstPath: String, quality: Int) {
        val dst = File(dstPath)
        dst.parentFile?.mkdirs()
        val tmp = File("$dstPath.tmp")
        FileOutputStream(tmp).use { out ->
            if (!bitmap.compress(Bitmap.CompressFormat.JPEG, quality, out)) {
                throw IllegalStateException("写入照片失败")
            }
            out.flush()
        }
        if (dst.exists()) dst.delete()
        if (!tmp.renameTo(dst)) {
            tmp.copyTo(dst, overwrite = true)
            tmp.delete()
        }
    }

    /**
     * 把 [srcPath] 转正、限制长边并另存为 JPEG 到 [dstPath]。
     * 用于系统选图导入：顺手把 HEIC/PNG 等也统一成浏览器和导出网页都能显示的 JPEG。
     */
    fun normalizeToFile(
        srcPath: String,
        dstPath: String,
        maxDim: Int = 2560,
        quality: Int = 90,
    ): Boolean {
        val bmp = loadOriented(srcPath, maxDim) ?: return false
        return try {
            saveJpeg(bmp, dstPath, quality)
            true
        } catch (_: Exception) {
            false
        } finally {
            bmp.recycle()
        }
    }

    /**
     * 把磁盘上的照片顺时针旋转 [degrees] 度并覆盖保存（先按 EXIF 转正再旋转）。
     * 返回旋转后的图像尺寸（用于调用方判断，不需要可忽略）。
     */
    fun rotateFile(path: String, degrees: Int): Boolean {
        val f = File(path)
        if (!f.exists()) throw IllegalStateException("照片文件不存在")
        val bmp = loadOriented(path, null) ?: throw IllegalStateException("无法读取照片")
        var out: Bitmap? = null
        try {
            val deg = ((degrees % 360) + 360) % 360
            if (deg == 0) return true
            val m = Matrix().apply { postRotate(deg.toFloat()) }
            val rotated = Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, m, true)
            out = rotated
            saveJpeg(rotated, path, 90)
            return true
        } finally {
            if (out != null && !out.isRecycled) out.recycle()
            if (!bmp.isRecycled) bmp.recycle()
        }
    }
}
