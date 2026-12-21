import com.juanmote.leapoffate.LoFObbBuilder;

import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.channels.FileChannel;
import java.util.HashMap;
import java.util.zip.CRC32;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;

// Prueba en PC (con -Xmx64m) de la reconstrucción OBB + verificación de bancos FMOD de Leap of Fate.
// Uso: java -Xmx64m -cp /tmp/obbtest ObbTest APK_GENERICA VARIANTE CARPETA_LoF_Data SALIDA.obb
public class ObbTest {
    public static void main(String[] a) throws Exception {
        final ZipFile apk = new ZipFile(a[0]);
        final File data = new File(a[2]);
        final HashMap<String, FileChannel> open = new HashMap<String, FileChannel>();
        LoFObbBuilder b = new LoFObbBuilder(true, new LoFObbBuilder.Io() {
            @Override public InputStream molde(String name) throws IOException {
                ZipEntry e = apk.getEntry("assets/lof/molde/" + name);
                if (e == null) throw new IOException("falta molde " + name);
                return apk.getInputStream(e);
            }
            @Override public FileChannel source(String name) throws IOException {
                FileChannel c = open.get(name);
                if (c == null) { c = new FileInputStream(new File(data, name)).getChannel(); open.put(name, c); }
                return c;
            }
            @Override public long base(String name) { return 0; }
            @Override public void progress(long d, long t) { }
        });
        ZipEntry manEntry = apk.getEntry("assets/lof/manifest-" + a[1] + ".txt");
        if (manEntry == null || !b.parse(apk.getInputStream(manEntry))) {
            throw new Exception("manifiesto invalido para " + a[1]);
        }
        String err = b.writeZip(new File(a[3]));
        for (FileChannel c : open.values()) c.close();
        apk.close();
        if (err != null) { System.err.println("ERROR OBB: " + err); System.exit(1); }

        // Verificar también bancos FMOD (tamaño + CRC32)
        byte[] buf = new byte[1 << 20];
        for (LoFObbBuilder.Src bk : b.mBanks) {
            File bf = new File(data, bk.name);
            if (!bf.isFile()) { System.err.println("ERROR: falta banco " + bk.name); System.exit(1); }
            CRC32 crc = new CRC32();
            long n = 0;
            FileInputStream fis = new FileInputStream(bf);
            try {
                int r;
                while ((r = fis.read(buf)) > 0) { crc.update(buf, 0, r); n += r; }
            } finally {
                fis.close();
            }
            if (n != bk.size || crc.getValue() != bk.crc) {
                System.err.println("ERROR CRC/tamaño banco " + bk.name + " (" + n + "/" + bk.size + ")");
                System.exit(1);
            }
        }
        System.out.println("OK " + a[1] + " OBB=" + b.zipSize() + " bytes, bancos FMOD=" + b.mBanks.size() + " verificados");
    }
}
