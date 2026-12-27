package vn.demo.yui

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.net.Uri
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import com.google.mlkit.vision.text.TextRecognizer
import android.os.Build
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlin.concurrent.thread
import android.os.Bundle
import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

private fun notifyUser(ctx:Context,key:String,title:String,body:String){
    val manager=ctx.getSystemService(NotificationManager::class.java)
    val channel="yui_alerts"
    if(Build.VERSION.SDK_INT>=26)manager.createNotificationChannel(NotificationChannel(channel,"Lịch và ca trực",NotificationManager.IMPORTANCE_HIGH))
    val open=Intent(ctx,MainActivity::class.java).putExtra("open",key).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
    val pi=PendingIntent.getActivity(ctx,key.hashCode(),open,PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    val builder=if(Build.VERSION.SDK_INT>=26)Notification.Builder(ctx,channel) else Notification.Builder(ctx)
    manager.notify(key.hashCode(),builder.setSmallIcon(android.R.drawable.ic_dialog_info).setContentTitle(title).setContentText(body).setContentIntent(pi).setAutoCancel(true).build())
}
class ReminderReceiver:BroadcastReceiver(){
    override fun onReceive(ctx:Context,i:Intent){notifyUser(ctx,i.getStringExtra("key")?:"",i.getStringExtra("title")?:"Yui",i.getStringExtra("body")?:"")}
}
class MainActivity:FlutterActivity(){
    private var reply:MethodChannel.Result?=null
    private var channel:MethodChannel?=null
    private var tts:TextToSpeech?=null
    private var ready=false
    override fun onCreate(state:Bundle?){super.onCreate(state)
        tts=TextToSpeech(this){ready=it==TextToSpeech.SUCCESS}
        if(Build.VERSION.SDK_INT>=33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)!=PackageManager.PERMISSION_GRANTED)
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS),59)
    }
    override fun onDestroy(){tts?.shutdown();super.onDestroy()}
    override fun onNewIntent(i:Intent){super.onNewIntent(i);setIntent(i);i.getStringExtra("open")?.let{channel?.invokeMethod("opened",it);i.removeExtra("open")}}
    override fun configureFlutterEngine(engine:FlutterEngine){
        super.configureFlutterEngine(engine)
        channel=MethodChannel(engine.dartExecutor.binaryMessenger,"yui/device")
        channel!!.setMethodCallHandler {call,result->
            try{
                val key=call.argument<String>("key")?:""
                when(call.method){
                    "databasePath" -> result.success(
                        getDatabasePath("yui.sqlite").apply { parentFile?.mkdirs() }.absolutePath
                    )
                    "recognizeSchedule" -> {
                        val image = File(requireNotNull(call.argument<String>("path"))).canonicalFile
                        require(image.parentFile == cacheDir.canonicalFile &&
                                image.name.startsWith("schedule-") && image.isFile) {
                            "Vui lòng chọn lại ảnh lịch."
                        }
                        recognizeSchedule(image, result)
                    }
                    "workPreviews" -> result.success(WorkNotifications.previews(call.argument<String>("source").orEmpty()))
                    "notificationAccess" -> {
                        startActivity(Intent(android.provider.Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                        result.success(null)
                    }
                    "alarmCache"->result.success(getSharedPreferences("planned",MODE_PRIVATE).all)
                    "storeAlarmCache"->{
                        val editor=getSharedPreferences("planned",MODE_PRIVATE).edit().clear()
                        (call.arguments as Map<*,*>).forEach{(k,v)->editor.putString(k.toString(),v.toString())}
                        editor.apply()
                        result.success(null)
                    }
                    "openService" -> {
                        val service = call.argument<String>("service")
                        require(service == "quo" || service == "chat")
                        val pkg = if (service == "quo") "com.openphone" else "com.google.android.apps.dynamite"
                        val web = if (service == "quo") "https://my.quo.com/" else "https://accounts.google.com/AccountChooser?continue=https%3A%2F%2Fchat.google.com%2F"
                        val native = packageManager.getLaunchIntentForPackage(pkg)
                        try {
                            startActivity(native ?: Intent(Intent.ACTION_VIEW, android.net.Uri.parse(web)))
                        } catch (e: ActivityNotFoundException) {
                            startActivity(Intent(Intent.ACTION_VIEW,android.net.Uri.parse(web)))
                        }
                        result.success(null)
                    }
                    "zone"->result.success(java.util.TimeZone.getDefault().id)
                    "wallpaper"->{
                        val source=File(call.argument<String>("path")!!)
                        val target=File(filesDir,"calendar-${System.currentTimeMillis()}.img")
                        source.copyTo(target,true);source.delete();result.success(target.absolutePath)
                    }
                    "launch"->{result.success(intent.getStringExtra("open"));intent.removeExtra("open")}
                    "images", "pickLegacy" -> {
                        check(reply == null) { "Đang chọn tệp." }
                        val images = call.method == "images"
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            // SQLite file providers use several different MIME types.
                            type = if (images) "image/*" else "*/*"
                            if (images) putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                        }
                        startActivityForResult(intent, if (images) 81 else 82)
                        reply = result
                    }
                    "dismiss"->{getSystemService(NotificationManager::class.java).cancel(key.hashCode());result.success(null)}
                    "alarm","cancel"->{
                        val title=call.argument<String>("title")?:"Yui"
                        val body=call.argument<String>("body")?:""
                        val i=Intent(this,ReminderReceiver::class.java).putExtra("key",key).putExtra("title",title).putExtra("body",body)
                        val pi=PendingIntent.getBroadcast(this,key.hashCode(),i,PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                        val alarm=getSystemService(AlarmManager::class.java)
                        if(call.method=="cancel"){alarm.cancel(pi);getSystemService(NotificationManager::class.java).cancel(key.hashCode())}
                        else{
                            val at=call.argument<Number>("at")?.toLong()?:0L
                            if(at>System.currentTimeMillis())alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,at,pi)
                            else{notifyUser(this,key,title,body);if(ready && call.argument<Boolean>("voice")==true)tts?.speak(title,TextToSpeech.QUEUE_ADD,null,key)}
                        }
                        result.success(null)
                    }
                    else->result.notImplemented()
                }
            }catch(e:Exception){result.error("device",e.message,null)}
        }
    }
    private fun recognizeSchedule(file: File, result: MethodChannel.Result) {
        // Both decoding and waiting for the on-device model happen off the UI thread.
        thread(name = "YuiScheduleOCR") {
            try {
                val image = InputImage.fromFilePath(applicationContext, Uri.fromFile(file))
                val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                val rows = try {
                    val text = Tasks.await(recognizer.process(image))
                    scheduleRows(text, file, image, recognizer)
                } finally {
                    recognizer.close()
                }
                result.success(rows)
            } catch (_: Exception) {
                result.error("ocr", "Không đọc được ảnh lịch. Hãy chọn ảnh rõ nét hơn.", null)
            }
        }
    }

    // ML Kit can return the period column and the course column in separate blocks.
    // Reassemble items at the same height before parsing the timetable top to bottom.
    private fun scheduleRows(
        text: Text, file: File, image: InputImage, recognizer: TextRecognizer
    ): String {
        val parts = text.textBlocks.flatMap { it.lines }
            .mapNotNull { line -> line.boundingBox?.let { it to line.text } }
            .sortedBy { it.first.centerY() }
        if (parts.isEmpty()) return text.text
        val rows = mutableListOf<MutableList<Pair<android.graphics.Rect, String>>>()
        for (part in parts) {
            val previous = rows.lastOrNull()?.first()?.first
            val box = part.first
            if (previous == null ||
                box.centerY() - previous.centerY() > minOf(previous.height(), box.height()) / 2) {
                rows.add(mutableListOf(part))
            } else {
                rows.last().add(part)
            }
        }
        // A narrow left column can lose the first digit. Retry just that row
        // at a larger scale and only accept a match with the same end period.
        val missing = Regex("""^[-–—]\s*(\d{1,2})\s+[Pp][Hh]""")
        var bitmap: Bitmap? = null
        var retries = 0
        try {
            return rows.joinToString("\n") { row ->
                val sorted = row.sortedBy { it.first.left }
                val line = sorted.joinToString(" ") { it.second }
                val end = missing.find(line)?.groupValues?.get(1)
                if (end == null || retries++ >= 8 || image.width.toLong() * image.height > 12000000) {
                    return@joinToString line
                }
                try {
                    val full = bitmap ?: (BitmapFactory.decodeFile(file.absolutePath) ?: return@joinToString line).also { bitmap = it }
                    if (full.width != image.width || full.height != image.height) return@joinToString line
                    val box = sorted.first().first
                    val top = (box.top - box.height() / 3).coerceAtLeast(0)
                    val bottom = (box.bottom + box.height() / 3).coerceAtMost(full.height)
                    val strip = Bitmap.createBitmap(full, 0, top, full.width, bottom - top)
                    val zoom = Bitmap.createScaledBitmap(strip, strip.width * 2, strip.height * 2, true)
                    try {
                        val retry = Tasks.await(recognizer.process(InputImage.fromBitmap(zoom, 0)))
                        val start = Regex("""^\s*(\d{1,2})\s*[-–—]\s*$end\b""")
                            .find(retry.text)?.groupValues?.get(1)
                        if (start == null) line else start + line
                    } finally {
                        zoom.recycle()
                        if (strip !== full) strip.recycle()
                    }
                } catch (_: Exception) { line }
            }
        } finally {
            bitmap?.recycle()
        }
    }

    private fun copyLegacy(uri: Uri, result: MethodChannel.Result) {
        thread(name = "YuiLegacyImport") {
            var cache: File? = null
            try {
                val file = File.createTempFile("yui-legacy-", ".sqlite", cacheDir)
                cache = file
                require(uri.scheme == "content")
                requireNotNull(contentResolver.openInputStream(uri)).use { input ->
                    file.outputStream().use { output ->
                        val buffer = ByteArray(32 * 1024)
                        var total = 0
                        while (true) {
                            val n = input.read(buffer)
                            if (n < 0) break
                            total += n
                            require(total <= 32 * 1024 * 1024)
                            output.write(buffer, 0, n)
                        }
                    }
                }
                // Dart deletes this temporary copy after closing the read-only database.
                result.success(file.absolutePath)
            } catch (_: Exception) {
                cache?.delete()
                result.error("legacy", "Không đọc được tệp. Chọn bản sao demo.sqlite tối đa 32 MB.", null)
            }
        }
    }

    @Deprecated("Android result")
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?){
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode!=81 && requestCode!=82)return
        val result=reply?:return
        reply=null
        if (requestCode == 82) {
            val uri = data?.data
            when {
                resultCode != RESULT_OK -> result.success(null)
                uri == null -> result.error("legacy", "Không mở được tệp đã chọn.", null)
                else -> copyLegacy(uri, result)
            }
            return
        }
        try{
            val paths=mutableListOf<String>()
            if(resultCode==RESULT_OK && data!=null){
                val clip=data.clipData
                val uris=if(clip!=null)(0 until clip.itemCount).map{clip.getItemAt(it).uri} else listOfNotNull(data.data)
                for(uri in uris){val file=File.createTempFile("schedule-",".img",cacheDir)
                    contentResolver.openInputStream(uri)?.use{input->file.outputStream().use{input.copyTo(it)}};paths.add(file.absolutePath)}
            }
            result.success(paths)
        }catch(e:Exception){result.error("image",e.message,null)}
    }
}
