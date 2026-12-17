package dev.synq.synq_mobile

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.media.MediaMetadataRetriever
import android.os.Build
import android.os.ParcelFileDescriptor
import android.util.Xml
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.zip.ZipFile
import org.xmlpull.v1.XmlPullParser

private const val edge = 640

// Render only the first page or a single frame on a background thread.
internal fun fileThumbnail(path: String, type: String): Any? {
    if (type == "docx") return wordExcerpt(path)
    val bitmap = when (type) {
        "pdf" -> ParcelFileDescriptor.open(File(path), ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
            PdfRenderer(fd).use { pdf ->
                pdf.openPage(0).use { page ->
                    val scale = edge.toFloat() / maxOf(page.width, page.height)
                    val image = Bitmap.createBitmap(
                        (page.width * scale).toInt().coerceIn(1, edge),
                        (page.height * scale).toInt().coerceIn(1, edge),
                        Bitmap.Config.ARGB_8888
                    )
                    image.eraseColor(Color.WHITE)
                    page.render(image, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                    image
                }
            }
        }
        "video" -> {
            if (Build.VERSION.SDK_INT < 27) return null
            val media = MediaMetadataRetriever()
            try {
                media.setDataSource(path)
                media.getScaledFrameAtTime(-1, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, edge, edge)
            } finally {
                media.release()
            }
        }
        else -> {
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(path, options)
            options.inJustDecodeBounds = false
            options.inSampleSize = 1
            while (maxOf(options.outWidth, options.outHeight) / options.inSampleSize > edge) {
                options.inSampleSize *= 2
            }
            BitmapFactory.decodeFile(path, options)
        }
    } ?: return null
    return try {
        ByteArrayOutputStream().use { buffer ->
            bitmap.compress(Bitmap.CompressFormat.JPEG, 88, buffer)
            buffer.toByteArray()
        }
    } finally {
        bitmap.recycle()
    }
}

private fun wordExcerpt(path: String): String? = ZipFile(path).use { archive ->
    val entry = archive.getEntry("word/document.xml") ?: return null
    if (entry.size !in 1L..2_097_152L) return null
    archive.getInputStream(entry).use { input ->
        val parser = Xml.newPullParser()
        parser.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false)
        parser.setInput(input, null)
        val text = StringBuilder()
        while (text.length < 512 && parser.next() != XmlPullParser.END_DOCUMENT) {
            if (parser.eventType == XmlPullParser.START_TAG && parser.name == "t") {
                text.append(parser.nextText().take(512))
            } else if (parser.eventType == XmlPullParser.END_TAG && parser.name == "p") {
                text.append(' ')
            }
        }
        text.toString().trim().take(512)
    }
}
