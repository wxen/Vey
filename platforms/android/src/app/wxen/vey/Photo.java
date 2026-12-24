// SPDX-License-Identifier: MIT
package app.wxen.vey;

import android.content.ContentResolver;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.media.ExifInterface;
import android.net.Uri;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;

/** Bound before allocating pixels, honor orientation and encode from a new RGB surface. */
final class Photo {
    private static final int MAX_FILE = 12 * 1024 * 1024;
    private static final int MAX_OUTPUT = 2 * 1024 * 1024;
    static final class Limit extends IOException {}

    private static byte[] source(ContentResolver resolver, Uri uri) throws IOException {
        try (InputStream stream=resolver.openInputStream(uri)) {
            if (stream==null) throw new IOException();
            byte[] buffer=new byte[32768];
            ByteArrayOutputStream data=new ByteArrayOutputStream(65536);
            int count;
            while ((count=stream.read(buffer))!=-1) {
                if (count==0 || data.size()+count>MAX_FILE) throw new Limit();
                data.write(buffer,0,count);
            }
            return data.toByteArray();
        }
    }

    private static byte[] encode(Bitmap source,int orientation,int limit,int quality) throws IOException {
        int w=source.getWidth(), h=source.getHeight();
        double rate=Math.min(1.0,(double)limit/Math.max(w,h));
        int width=Math.max(1,(int)Math.round(rate*(orientation>=5?h:w)));
        int height=Math.max(1,(int)Math.round(rate*(orientation>=5?w:h)));
        Bitmap flat=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);
        try {
            float W=width,H=height;
            float[][] corners={{0,0,W,0,0,H},{W,0,0,0,W,H},{W,H,0,H,W,0},{0,H,W,H,0,0},
                {0,0,0,H,W,0},{W,0,W,H,0,0},{W,H,W,0,0,H},{0,H,0,0,W,H}};
            Matrix matrix=new Matrix();
            if (!matrix.setPolyToPoly(new float[]{0,0,w,0,0,h},0,corners[orientation-1],0,3))
                throw new IOException();
            Canvas canvas=new Canvas(flat);
            canvas.drawColor(Color.WHITE);
            canvas.drawBitmap(source,matrix,new Paint(Paint.FILTER_BITMAP_FLAG));
            ByteArrayOutputStream clean=new ByteArrayOutputStream();
            if (!flat.compress(Bitmap.CompressFormat.JPEG,quality,clean)) throw new IOException();
            return clean.toByteArray();
        } finally {flat.recycle();}
    }

    static byte[][] prepare(ContentResolver resolver, Uri uri) throws IOException {
        byte[] bytes=source(resolver,uri);
        BitmapFactory.Options opts=new BitmapFactory.Options();
        opts.inJustDecodeBounds=true;
        BitmapFactory.decodeByteArray(bytes,0,bytes.length,opts);
        if (!"image/jpeg".equals(opts.outMimeType) && !"image/png".equals(opts.outMimeType))
            throw new IOException();
        int w=opts.outWidth,h=opts.outHeight;
        if(w<=0 || h<=0 || Math.max(w,h)>8192 || (long)w*h>36000000L) throw new Limit();
        int orientation=1;
        try {
            ExifInterface exif=new ExifInterface(new ByteArrayInputStream(bytes));
            orientation=exif.getAttributeInt(ExifInterface.TAG_ORIENTATION,1);
        } catch(IOException ignored) {}
        if (orientation<1||orientation>8) orientation=1;
        opts.inJustDecodeBounds=false;
        opts.inPreferredConfig=Bitmap.Config.ARGB_8888;
        opts.inSampleSize=1;
        while (Math.max(w,h)/opts.inSampleSize>2560) opts.inSampleSize*=2;
        Bitmap pixels=BitmapFactory.decodeByteArray(bytes,0,bytes.length,opts);
        if(pixels==null)throw new IOException();
        try {
            byte[] main=encode(pixels,orientation,1536,84);
            if (main.length>MAX_OUTPUT) main=encode(pixels,orientation,1024,72);
            if (main.length>MAX_OUTPUT) throw new Limit();
            return new byte[][]{main,encode(pixels,orientation,192,76)};
        } finally {pixels.recycle();}
    }
}
