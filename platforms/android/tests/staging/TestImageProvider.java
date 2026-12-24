// SPDX-License-Identifier: MIT
package app.wxen.vey.qa;

import android.content.ContentProvider;
import android.content.ContentValues;
import android.database.Cursor;
import android.database.MatrixCursor;
import android.provider.OpenableColumns;
import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.media.ExifInterface;
import android.net.Uri;
import android.os.ParcelFileDescriptor;
import java.io.File;
import java.io.FileNotFoundException;
import java.io.FileOutputStream;

/** Isolated staging provider. Serves a synthetic JPEG and the encrypted test
 * document in this app's private cache. No camera or media-library access. */
public final class TestImageProvider extends ContentProvider {
    static final Uri TEST=Uri.parse("content://app.wxen.vey.staging.image/test");
    static final Uri ARCHIVE=Uri.parse("content://app.wxen.vey.staging.image/document");
    @Override public boolean onCreate() {return true;}
    @Override public String getType(Uri uri) {return ARCHIVE.equals(uri)?"application/octet-stream":"image/jpeg";}
    @Override public Cursor query(Uri uri,String[] a,String b,String[] c,String d) {
        if(!ARCHIVE.equals(uri))return null;
        MatrixCursor result=new MatrixCursor(new String[]{OpenableColumns.DISPLAY_NAME});
        result.addRow(new Object[]{"Sample.VEYTRANSFER"});
        return result;
    }
    @Override public Uri insert(Uri uri,ContentValues values) {throw new UnsupportedOperationException();}
    @Override public int delete(Uri uri,String s,String[] a) {throw new UnsupportedOperationException();}
    @Override public int update(Uri uri,ContentValues values,String s,String[] a) {throw new UnsupportedOperationException();}

    @Override public ParcelFileDescriptor openFile(Uri uri,String mode) throws FileNotFoundException {
        if(ARCHIVE.equals(uri)) {
            if(!"r".equals(mode)&&!"wt".equals(mode))throw new FileNotFoundException("BadMode");
            File file=new File(getContext().getCacheDir(),"sample.veytransfer");
            return ParcelFileDescriptor.open(file,ParcelFileDescriptor.parseMode(mode));
        }
        if(!"r".equals(mode) || !TEST.equals(uri)) throw new FileNotFoundException("BadMode");
        File file=new File(getContext().getCacheDir(),"synthetic.jpg");
        Bitmap image=Bitmap.createBitmap(2400,1200,Bitmap.Config.ARGB_8888);
        try {
            Canvas canvas=new Canvas(image);
            canvas.drawColor(Color.rgb(21,151,138));
            Paint paint=new Paint();
            paint.setColor(Color.rgb(242,86,61));
            canvas.drawRect(1200,0,2400,1200,paint);
            try(FileOutputStream out=new FileOutputStream(file)) {
                if(!image.compress(Bitmap.CompressFormat.JPEG,91,out))throw new FileNotFoundException();
            }
            ExifInterface details=new ExifInterface(file.getAbsolutePath());
            details.setAttribute(ExifInterface.TAG_MAKE,"VEYSYNTHETICMARKER");
            details.setAttribute(ExifInterface.TAG_ORIENTATION,"6");
            details.setAttribute(ExifInterface.TAG_GPS_LATITUDE_REF,"N");
            details.setAttribute(ExifInterface.TAG_GPS_LATITUDE,"10/1,0/1,0/1");
            details.setAttribute(ExifInterface.TAG_GPS_LONGITUDE_REF,"E");
            details.setAttribute(ExifInterface.TAG_GPS_LONGITUDE,"10/1,0/1,0/1");
            details.saveAttributes();
            return ParcelFileDescriptor.open(file,ParcelFileDescriptor.MODE_READ_ONLY);
        } catch(Exception e) {
            throw new FileNotFoundException(e.getClass().getSimpleName());
        }
        finally {image.recycle();}
    }
}
