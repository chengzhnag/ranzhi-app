package com.ranzhi.ranzhi_app

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.drawable.GradientDrawable
import android.media.ExifInterface
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageCapture
import androidx.camera.core.ImageCaptureException
import androidx.camera.core.Preview
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import java.io.File
import java.io.FileOutputStream
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * 「时光记」内置拍照页（原生 CameraX）。
 *
 * 照片直接写到 App 私有目录里由 Flutter 传入的 outputPath：
 *  - 全程不调用 MediaStore、不触发媒体扫描，不写公共 Pictures 目录；
 *  - 照片文件不进手机图库 / 微信选图；
 *  - 支持后置 / 前置镜头切换（没有前摄的设备自动隐藏切换按钮）；
 *  - 前置照片按预览所见做镜像；按 EXIF 旋转像素，保证各机型方向一致；
 *  - 输出长边限制在 2560px 以内（JPEG 90），省空间、列表加载快。
 *
 * 结果：RESULT_OK + EXTRA path；用户关闭返回 RESULT_CANCELED；
 * 权限被拒或初始化失败返回 RESULT_FIRST_USER + error 文案。
 */
class MomentCameraActivity : FragmentActivity() {

    companion object {
        const val EXTRA_OUTPUT_PATH = "outputPath"
        const val RESULT_PATH = "path"
        const val RESULT_ERROR = "error"
        private const val REQ_PERMISSION = 9101
    }

    private lateinit var previewView: PreviewView
    private lateinit var topBar: LinearLayout
    private lateinit var bottomBar: LinearLayout
    private lateinit var flipButton: GlyphButton
    private lateinit var lensText: TextView
    private lateinit var shutter: ShutterButton

    private var cameraProvider: ProcessCameraProvider? = null
    private var imageCapture: ImageCapture? = null
    private var lensFacing = CameraSelector.LENS_FACING_BACK
    private var busy = false
    private var outputPath: String = ""
    private val main = Handler(Looper.getMainLooper())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        outputPath = intent.getStringExtra(EXTRA_OUTPUT_PATH) ?: ""
        if (outputPath.isBlank()) {
            finishWithError("缺少照片保存路径")
            return
        }

        // 拍照期间保持亮屏，沉浸式透明系统栏。
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isStatusBarContrastEnforced = false
            window.isNavigationBarContrastEnforced = false
        }
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility =
            View.SYSTEM_UI_FLAG_LAYOUT_STABLE or
                View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN or
                View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION

        buildUi()

        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            startCamera()
        } else {
            ActivityCompat.requestPermissions(
                this,
                arrayOf(Manifest.permission.CAMERA),
                REQ_PERMISSION,
            )
        }
    }

    private fun dp(v: Float): Float = v * resources.displayMetrics.density

    private fun buildUi() {
        val root = FrameLayout(this).apply { setBackgroundColor(Color.BLACK) }

        previewView = PreviewView(this).apply {
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
            scaleType = PreviewView.ScaleType.FILL_CENTER
        }
        root.addView(previewView)

        // 顶部栏：关闭（左） · 当前镜头标签 · 切换镜头（右）
        topBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP,
            )
        }
        val closeBtn = GlyphButton(this, GlyphButton.CLOSE).apply {
            contentDescription = "关闭相机"
            setOnClickListener {
                if (busy) return@setOnClickListener
                setResult(RESULT_CANCELED)
                finishWithFade()
            }
        }
        val spacer = View(this).apply {
            layoutParams = LinearLayout.LayoutParams(0, 1, 1f)
        }
        lensText = TextView(this).apply {
            text = "后置镜头"
            textSize = 11f
            setTextColor(Color.argb(235, 255, 255, 255))
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                cornerRadius = dp(13f)
                setColor(Color.argb(118, 0, 0, 0))
            }
            setPadding(dp(10f).toInt(), dp(5f).toInt(), dp(10f).toInt(), dp(5f).toInt())
        }
        val gap = View(this).apply {
            layoutParams = LinearLayout.LayoutParams(dp(10f).toInt(), 1)
        }
        flipButton = GlyphButton(this, GlyphButton.FLIP).apply {
            contentDescription = "切换前后镜头"
            setOnClickListener { switchLens() }
        }
        topBar.addView(closeBtn)
        topBar.addView(spacer)
        topBar.addView(lensText)
        topBar.addView(gap)
        topBar.addView(flipButton)
        root.addView(topBar)

        // 底部栏：隐私提示 + 快门
        bottomBar = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            layoutParams = FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM,
            )
        }
        val hint = TextView(this).apply {
            text = "照片只保存在然之内部，不会进入手机图库"
            textSize = 11f
            setTextColor(Color.argb(228, 255, 255, 255))
            gravity = Gravity.CENTER
            background = GradientDrawable().apply {
                cornerRadius = dp(13f)
                setColor(Color.argb(125, 0, 0, 0))
            }
            setPadding(dp(11f).toInt(), dp(5f).toInt(), dp(11f).toInt(), dp(5f).toInt())
        }
        shutter = ShutterButton(this).apply {
            contentDescription = "拍照"
            setOnClickListener { takePhoto() }
        }
        val shutterLp = LinearLayout.LayoutParams(dp(80f).toInt(), dp(80f).toInt()).apply {
            topMargin = dp(16f).toInt()
        }
        bottomBar.addView(hint)
        bottomBar.addView(shutter, shutterLp)
        root.addView(bottomBar)

        setContentView(root)

        @Suppress("DEPRECATION")
        root.setOnApplyWindowInsetsListener { _, insets ->
            topBar.setPadding(
                dp(16f).toInt(),
                dp(10f).toInt() + insets.systemWindowInsetTop,
                dp(16f).toInt(),
                0,
            )
            bottomBar.setPadding(
                dp(20f).toInt(),
                dp(8f).toInt(),
                dp(20f).toInt(),
                dp(14f).toInt() + insets.systemWindowInsetBottom,
            )
            insets
        }
    }

    // ── 相机生命周期 ────────────────────────────────────────────────────

    private fun startCamera() {
        val future = ProcessCameraProvider.getInstance(this)
        future.addListener({
            try {
                cameraProvider = future.get()
                bindUseCases()
            } catch (e: Exception) {
                finishWithError("相机初始化失败：${e.message ?: "未知错误"}")
            }
        }, ContextCompat.getMainExecutor(this))
    }

    private fun bindUseCases() {
        val provider = cameraProvider ?: return
        provider.unbindAll()
        val preview = Preview.Builder().build().also {
            it.setSurfaceProvider(previewView.surfaceProvider)
        }
        val capture = ImageCapture.Builder()
            .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY)
            .setTargetRotation(windowManager.defaultDisplay.rotation)
            .build()
        val selector = CameraSelector.Builder().requireLensFacing(lensFacing).build()
        imageCapture = null
        try {
            provider.bindToLifecycle(this, selector, preview, capture)
            imageCapture = capture
        } catch (e: Exception) {
            if (lensFacing == CameraSelector.LENS_FACING_FRONT) {
                // 个别设备前摄不可用：退回后置。
                lensFacing = CameraSelector.LENS_FACING_BACK
                bindUseCases()
                return
            }
            toast("相机启动失败：${e.message ?: "请检查是否被其他应用占用"}")
        }
        updateLensUi(provider)
    }

    private fun updateLensUi(provider: ProcessCameraProvider) {
        val hasFront = try {
            provider.hasCamera(CameraSelector.DEFAULT_FRONT_CAMERA)
        } catch (_: Exception) {
            false
        }
        val hasBack = try {
            provider.hasCamera(CameraSelector.DEFAULT_BACK_CAMERA)
        } catch (_: Exception) {
            false
        }
        flipButton.visibility = if (hasFront && hasBack) View.VISIBLE else View.GONE
        lensText.text = when (lensFacing) {
            CameraSelector.LENS_FACING_FRONT -> "前置镜头"
            else -> "后置镜头"
        }
    }

    private fun switchLens() {
        if (busy) return
        val provider = cameraProvider ?: return
        val next = if (lensFacing == CameraSelector.LENS_FACING_BACK) {
            CameraSelector.LENS_FACING_FRONT
        } else {
            CameraSelector.LENS_FACING_BACK
        }
        val available = try {
            provider.hasCamera(
                CameraSelector.Builder().requireLensFacing(next).build(),
            )
        } catch (_: Exception) {
            false
        }
        if (!available) {
            toast("没有可用的${if (next == CameraSelector.LENS_FACING_FRONT) "前置" else "后置"}摄像头")
            return
        }
        lensFacing = next
        bindUseCases()
    }

    // ── 拍照与保存 ──────────────────────────────────────────────────────

    private fun takePhoto() {
        if (busy) return
        val capture = imageCapture ?: return
        busy = true
        shutter.setBusy(true)
        flipButton.isEnabled = false
        val front = lensFacing == CameraSelector.LENS_FACING_FRONT
        val tmp = File("$outputPath.tmp.jpg")
        val options = ImageCapture.OutputFileOptions.Builder(tmp).build()
        capture.takePicture(
            options,
            ContextCompat.getMainExecutor(this),
            object : ImageCapture.OnImageSavedCallback {
                override fun onImageSaved(outputFileResults: ImageCapture.OutputFileResults) {
                    Thread {
                        val ok = processPhoto(tmp, outputPath, front)
                        main.post {
                            if (ok) {
                                val data = Intent().putExtra(RESULT_PATH, outputPath)
                                setResult(RESULT_OK, data)
                                finishWithFade()
                            } else {
                                busy = false
                                shutter.setBusy(false)
                                flipButton.isEnabled = true
                                toast("照片保存失败，请重试")
                            }
                        }
                    }.start()
                }

                override fun onError(exception: ImageCaptureException) {
                    busy = false
                    shutter.setBusy(false)
                    flipButton.isEnabled = true
                    try {
                        if (tmp.exists()) tmp.delete()
                    } catch (_: Exception) {
                    }
                    toast("拍照失败：${exception.message ?: "请重试"}")
                }
            },
        )
    }

    /**
     * 后处理：按 EXIF 把像素旋转到正向；前置水平镜像（所见即所得）；
     * 长边压到 2560px 内；压缩为 JPEG 90 写到 destPath。
     */
    private fun processPhoto(tmp: File, destPath: String, front: Boolean): Boolean {
        return try {
            if (!tmp.exists()) return false
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(tmp.absolutePath, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return false
            val maxDim = max(bounds.outWidth, bounds.outHeight)
            var sample = 1
            while (maxDim / (sample * 2) >= 3200) sample *= 2
            val opts = BitmapFactory.Options().apply {
                inSampleSize = sample
                inPreferredConfig = Bitmap.Config.ARGB_8888
            }
            val raw = BitmapFactory.decodeFile(tmp.absolutePath, opts) ?: return false

            val orientation = try {
                ExifInterface(tmp.absolutePath).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL,
                )
            } catch (_: Exception) {
                ExifInterface.ORIENTATION_NORMAL
            }
            val rotateDeg = when (orientation) {
                ExifInterface.ORIENTATION_ROTATE_90 -> 90
                ExifInterface.ORIENTATION_ROTATE_180 -> 180
                ExifInterface.ORIENTATION_ROTATE_270 -> 270
                else -> 0
            }
            var out: Bitmap = if (rotateDeg != 0) {
                val m = Matrix().apply { postRotate(rotateDeg.toFloat()) }
                Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
            } else {
                raw
            }
            if (out !== raw) raw.recycle()

            if (front) {
                // 前置：以图片自身宽度为轴做水平翻转，避免镜像后跑出画布。
                val m = Matrix().apply {
                    setScale(-1f, 1f)
                    postTranslate(out.width.toFloat(), 0f)
                }
                val mirrored = Bitmap.createBitmap(out, 0, 0, out.width, out.height, m, true)
                if (mirrored !== out) out.recycle()
                out = mirrored
            }

            val longEdge = max(out.width, out.height)
            if (longEdge > 2560) {
                val s = 2560f / longEdge
                val scaled = Bitmap.createScaledBitmap(
                    out,
                    (out.width * s).roundToInt().coerceAtLeast(1),
                    (out.height * s).roundToInt().coerceAtLeast(1),
                    true,
                )
                if (scaled !== out) out.recycle()
                out = scaled
            }

            val dest = File(destPath)
            dest.parentFile?.mkdirs()
            val tmpOut = File("$destPath.out")
            FileOutputStream(tmpOut).use { fos ->
                out.compress(Bitmap.CompressFormat.JPEG, 90, fos)
            }
            out.recycle()
            if (dest.exists()) dest.delete()
            if (!tmpOut.renameTo(dest)) {
                tmpOut.copyTo(dest, overwrite = true)
                tmpOut.delete()
            }
            try {
                tmp.delete()
            } catch (_: Exception) {
            }
            true
        } catch (e: Exception) {
            try {
                if (tmp.exists()) tmp.delete()
            } catch (_: Exception) {
            }
            false
        }
    }

    // ── 权限与回退 ──────────────────────────────────────────────────────

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQ_PERMISSION) return
        if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            startCamera()
        } else {
            finishWithError("需要相机权限才能拍照。请在系统「设置 → 应用 → 然之 → 权限」中允许使用相机")
        }
    }

    @Deprecated("FragmentActivity 旧版返回回调")
    override fun onBackPressed() {
        if (busy) return
        setResult(RESULT_CANCELED)
        super.onBackPressed()
    }

    private fun finishWithError(message: String) {
        setResult(RESULT_FIRST_USER, Intent().putExtra(RESULT_ERROR, message))
        finishWithFade()
    }

    private fun finishWithFade() {
        finish()
        @Suppress("DEPRECATION")
        overridePendingTransition(android.R.anim.fade_in, android.R.anim.fade_out)
    }

    private fun toast(message: String) {
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show()
    }

    override fun onDestroy() {
        main.removeCallbacksAndMessages(null)
        super.onDestroy()
    }
}

/** 顶部圆形图标按钮：关闭（X）/ 切换镜头（双向箭头），Canvas 直接绘制保证清晰。 */
private class GlyphButton(context: Context, private val kind: Int) : View(context) {

    companion object {
        const val CLOSE = 0
        const val FLIP = 1
    }

    private val density = resources.displayMetrics.density
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = Paint.Style.STROKE
        strokeWidth = 2.2f * density
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }

    init {
        background = GradientDrawable().apply {
            shape = GradientDrawable.OVAL
            setColor(Color.argb(125, 0, 0, 0))
        }
        isClickable = true
        isFocusable = true
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val s = (46f * density).toInt()
        setMeasuredDimension(s, s)
    }

    override fun setEnabled(enabled: Boolean) {
        super.setEnabled(enabled)
        alpha = if (enabled) 1f else 0.4f
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val cx = width / 2f
        val cy = height / 2f
        if (kind == CLOSE) {
            val r = 7f * density
            canvas.drawLine(cx - r, cy - r, cx + r, cy + r, stroke)
            canvas.drawLine(cx + r, cy - r, cx - r, cy + r, stroke)
        } else {
            val w = 10.5f * density
            val h = 4.2f * density
            val head = 4.4f * density
            // 上箭头向右
            canvas.drawLine(cx - w, cy - h, cx + w, cy - h, stroke)
            canvas.drawPath(
                Path().apply {
                    moveTo(cx + w, cy - h - head)
                    lineTo(cx + w + head, cy - h)
                    lineTo(cx + w, cy - h + head)
                },
                stroke,
            )
            // 下箭头向左
            canvas.drawLine(cx + w, cy + h, cx - w, cy + h, stroke)
            canvas.drawPath(
                Path().apply {
                    moveTo(cx - w, cy + h - head)
                    lineTo(cx - w - head, cy + h)
                    lineTo(cx - w, cy + h + head)
                },
                stroke,
            )
        }
    }
}

/** 快门：白色圆环 + 实心内圆，按下时变淡给出即时反馈。 */
private class ShutterButton(context: Context) : View(context) {

    private val density = resources.displayMetrics.density
    private val ring = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = Paint.Style.STROKE
        strokeWidth = 3.5f * density
    }
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Color.WHITE
        style = Paint.Style.FILL
    }
    private var busy = false

    init {
        isClickable = true
        isFocusable = true
    }

    fun setBusy(value: Boolean) {
        busy = value
        invalidate()
    }

    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        val s = (80f * density).toInt()
        setMeasuredDimension(s, s)
    }

    override fun drawableStateChanged() {
        super.drawableStateChanged()
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val cx = width / 2f
        val cy = height / 2f
        canvas.drawCircle(cx, cy, width / 2f - 2.5f * density, ring)
        fill.alpha = when {
            busy -> 110
            isPressed -> 195
            else -> 255
        }
        canvas.drawCircle(cx, cy, width / 2f - 11f * density, fill)
    }
}
