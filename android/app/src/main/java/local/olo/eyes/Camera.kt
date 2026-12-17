package local.olo.eyes

import android.os.SystemClock
import androidx.activity.ComponentActivity
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.face.FaceDetection
import com.google.mlkit.vision.face.FaceDetectorOptions

class Tracking(private val app: ComponentActivity,private val model: CompanionState) {
    private val main = ContextCompat.getMainExecutor(app)
    private var lastFrame = 0L
    fun stalled() = SystemClock.elapsedRealtime()-lastFrame > 7500L
    private var generation = 0
    private var release: (() -> Unit)? = null
    fun stop() {
        generation++
        release?.invoke()
        release = null
        model.face = null
    }
    @androidx.annotation.OptIn(androidx.camera.core.ExperimentalGetImage::class)
    fun start() {
        stop()
        lastFrame=SystemClock.elapsedRealtime()
        val n = generation
        val future = ProcessCameraProvider.getInstance(app)
        future.addListener({
            if(n != generation) return@addListener
            try {
                val provider = future.get()
                val detector = FaceDetection.getClient(FaceDetectorOptions.Builder()
                    .setPerformanceMode(FaceDetectorOptions.PERFORMANCE_MODE_FAST).build())
                val analysis = ImageAnalysis.Builder()
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
                release = { analysis.clearAnalyzer(); provider.unbind(analysis); detector.close() }
                var last = 0L
                var seen = SystemClock.elapsedRealtime()
                analysis.setAnalyzer(main) { frame ->
                    val now = SystemClock.elapsedRealtime()
                    lastFrame=now
                    val interval = if(model.eco && now-seen > model.absent*1000) model.slow else model.fast
                    val image = frame.image
                    if (n!=generation || now-last < interval || image == null) {
                        frame.close()
                        return@setAnalyzer
                    }
                    last = now
                    val angle = frame.imageInfo.rotationDegrees
                    val w = if(angle%180==0) frame.width else frame.height
                    val h = if(angle%180==0) frame.height else frame.width
                    try {
                        detector.process(InputImage.fromMediaImage(image,angle)).addOnCompleteListener(main) { task ->
                            frame.close()
                            if(n==generation) {
                                val box = if(task.isSuccessful) task.result.maxByOrNull { it.boundingBox.width() }?.boundingBox else null
                                if(box != null) {
                                    seen = now
                                    model.face = (1f-2f*box.exactCenterX()/w) to (2f*box.exactCenterY()/h-1f)
                                } else if(now-seen > 1000) model.face = null
                                model.cameraStatus = if(task.isSuccessful) "检测间隔 ${interval}ms" else "人脸检测失败"
                            }
                        }
                    } catch (_: Exception) { frame.close() }
                }
                provider.bindToLifecycle(app,CameraSelector.DEFAULT_FRONT_CAMERA,analysis)
            } catch (_: Exception) { stop(); model.cameraStatus = "前置相机不可用" }
        },main)
    }
}
