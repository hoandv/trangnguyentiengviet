// Xuất chữ + ảnh của PDF theo đúng thứ tự trên trang.
// Ảnh được lưu ra file và chèn vào chỗ tương ứng dưới dạng dòng {{IMG:<url>}}.
// Chạy (không cần biên dịch, JDK 11+):
//   java -cp lib/pdfbox-app.jar PdfDump.java <input.pdf> <output.txt> <thư mục ảnh> <tiền tố url>
import org.apache.pdfbox.Loader;
import org.apache.pdfbox.contentstream.PDFStreamEngine;
import org.apache.pdfbox.contentstream.operator.DrawObject;
import org.apache.pdfbox.contentstream.operator.Operator;
import org.apache.pdfbox.contentstream.operator.state.*;
import org.apache.pdfbox.cos.COSBase;
import org.apache.pdfbox.cos.COSName;
import org.apache.pdfbox.pdmodel.PDDocument;
import org.apache.pdfbox.pdmodel.PDPage;
import org.apache.pdfbox.pdmodel.graphics.PDXObject;
import org.apache.pdfbox.pdmodel.graphics.form.PDFormXObject;
import org.apache.pdfbox.pdmodel.graphics.image.PDImageXObject;
import org.apache.pdfbox.text.PDFTextStripper;
import org.apache.pdfbox.text.TextPosition;
import org.apache.pdfbox.util.Matrix;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;

public class PdfDump {
    /** Một phần tử trên trang: dòng chữ hoặc ảnh, kèm toạ độ y tính từ mép trên. */
    static class Item {
        final float y; final String text; final boolean image;
        Item(float y, String text, boolean image) { this.y = y; this.text = text; this.image = image; }
    }

    /** Thu các dòng chữ của 1 trang cùng toạ độ y. */
    static class LineStripper extends PDFTextStripper {
        final List<Item> lines = new ArrayList<>();
        private final StringBuilder cur = new StringBuilder();
        private float curY = -1;
        private float lastEndX = -1;
        LineStripper() throws IOException { super(); setSortByPosition(true); }
        @Override protected void writeString(String text, List<TextPosition> positions) {
            if (!positions.isEmpty()) {
                TextPosition first = positions.get(0), last = positions.get(positions.size() - 1);
                if (curY < 0) curY = first.getYDirAdj();
                // khoảng trống lớn giữa 2 đoạn chữ cùng dòng = 2 ô khác nhau của bảng -> đánh dấu bằng tab
                if (lastEndX >= 0 && first.getXDirAdj() - lastEndX > 24) {
                    int n = cur.length();
                    if (n > 0 && cur.charAt(n - 1) == ' ') cur.setLength(n - 1);
                    cur.append('\t');
                }
                lastEndX = last.getXDirAdj() + last.getWidthDirAdj();
            }
            cur.append(text);
        }
        @Override protected void writeWordSeparator() { cur.append(' '); }
        @Override protected void writeLineSeparator() { flush(); }
        @Override protected void writeParagraphEnd() { flush(); }
        @Override protected void writePageEnd() { flush(); }
        private void flush() {
            if (cur.length() > 0) lines.add(new Item(curY < 0 ? 0 : curY, cur.toString(), false));
            cur.setLength(0); curY = -1; lastEndX = -1;
        }
    }

    /** Tìm ảnh vẽ trên trang và vị trí của chúng (theo ví dụ PrintImageLocations của PDFBox). */
    static class ImageFinder extends PDFStreamEngine {
        final List<float[]> found = new ArrayList<>();     // {top, width, height}
        final List<PDImageXObject> images = new ArrayList<>();
        float pageHeight, pageWidth;
        ImageFinder() {
            addOperator(new Concatenate(this));
            addOperator(new DrawObject(this));
            addOperator(new SetGraphicsStateParameters(this));
            addOperator(new Save(this));
            addOperator(new Restore(this));
            addOperator(new SetMatrix(this));
        }
        @Override protected void processOperator(Operator operator, List<COSBase> operands) throws IOException {
            if ("Do".equals(operator.getName()) && !operands.isEmpty() && operands.get(0) instanceof COSName) {
                PDXObject x = getResources().getXObject((COSName) operands.get(0));
                if (x instanceof PDImageXObject) {
                    Matrix m = getGraphicsState().getCurrentTransformationMatrix();
                    float w = Math.abs(m.getScalingFactorX()), h = Math.abs(m.getScalingFactorY());
                    float top = pageHeight - (m.getTranslateY() + h);
                    found.add(new float[] { top, w, h });
                    images.add((PDImageXObject) x);
                } else if (x instanceof PDFormXObject) {
                    showForm((PDFormXObject) x);
                }
            } else {
                super.processOperator(operator, operands);
            }
        }
    }

    /** Ảnh gần như trắng hoàn toàn (ít hơn 2% điểm ảnh có màu) -> không phải hình minh hoạ. */
    static boolean isBlank(BufferedImage bi) {
        int w = bi.getWidth(), h = bi.getHeight();
        int stepX = Math.max(1, w / 200), stepY = Math.max(1, h / 200);
        long total = 0, inked = 0;
        boolean alpha = bi.getColorModel().hasAlpha();
        for (int y = 0; y < h; y += stepY) {
            for (int x = 0; x < w; x += stepX) {
                int argb = bi.getRGB(x, y);
                total++;
                if (alpha && ((argb >>> 24) & 0xff) < 32) continue;    // điểm trong suốt
                int r = (argb >> 16) & 0xff, g = (argb >> 8) & 0xff, b = argb & 0xff;
                if (r < 225 || g < 225 || b < 225) inked++;
            }
        }
        return total == 0 || inked * 100 < total * 2;
    }

    /** Cắt bỏ phần nền trắng (và các đường viền rất mờ) quanh hình; trả về null nếu không còn gì. */
    static BufferedImage trimWhite(BufferedImage bi) {
        int w = bi.getWidth(), h = bi.getHeight();
        int minX = w, minY = h, maxX = -1, maxY = -1;
        boolean alpha = bi.getColorModel().hasAlpha();
        for (int y = 0; y < h; y++) {
            for (int x = 0; x < w; x++) {
                int argb = bi.getRGB(x, y);
                if (alpha && ((argb >>> 24) & 0xff) < 32) continue;
                int r = (argb >> 16) & 0xff, g = (argb >> 8) & 0xff, b = argb & 0xff;
                if (r < 200 || g < 200 || b < 200 || Math.max(r, Math.max(g, b)) - Math.min(r, Math.min(g, b)) > 40) {
                    if (x < minX) minX = x; if (x > maxX) maxX = x;
                    if (y < minY) minY = y; if (y > maxY) maxY = y;
                }
            }
        }
        if (maxX < 0) return null;
        int pad = 4;
        minX = Math.max(0, minX - pad); minY = Math.max(0, minY - pad);
        maxX = Math.min(w - 1, maxX + pad); maxY = Math.min(h - 1, maxY + pad);
        int cw = maxX - minX + 1, ch = maxY - minY + 1;
        if (cw < 24 || ch < 24) return null;
        if (cw >= w - 2 && ch >= h - 2) return bi;
        return bi.getSubimage(minX, minY, cw, ch);
    }

    public static void main(String[] args) throws Exception {
        File in = new File(args[0]);
        File out = new File(args[1]);
        File imgDir = new File(args[2]);
        String urlPrefix = args[3];
        imgDir.mkdirs();
        try (PDDocument doc = Loader.loadPDF(in)) {
            int n = doc.getNumberOfPages();
            // Đếm số trang mà mỗi ảnh xuất hiện -> ảnh lặp lại ở nhiều trang (logo, khung trang trí) sẽ bị bỏ
            Map<Object, Integer> seen = new HashMap<>();
            List<ImageFinder> finders = new ArrayList<>();
            for (int i = 0; i < n; i++) {
                PDPage page = doc.getPage(i);
                ImageFinder f = new ImageFinder();
                f.pageHeight = page.getCropBox().getHeight();
                f.pageWidth = page.getCropBox().getWidth();
                f.processPage(page);
                finders.add(f);
                Set<Object> onPage = new HashSet<>();
                for (PDImageXObject im : f.images) onPage.add(im.getCOSObject());
                for (Object o : onPage) seen.merge(o, 1, Integer::sum);
            }
            StringBuilder sb = new StringBuilder();
            int imgNo = 0;
            Map<Object, String> saved = new HashMap<>();
            for (int i = 0; i < n; i++) {
                LineStripper ls = new LineStripper();
                ls.setStartPage(i + 1); ls.setEndPage(i + 1);
                ls.getText(doc);
                List<Item> items = new ArrayList<>(ls.lines);
                ImageFinder f = finders.get(i);
                for (int k = 0; k < f.images.size(); k++) {
                    PDImageXObject im = f.images.get(k);
                    float[] p = f.found.get(k);
                    if (p[1] < 40 || p[2] < 30) continue;                   // ảnh quá nhỏ (đường kẻ, biểu tượng)
                    if (seen.getOrDefault(im.getCOSObject(), 0) > 2) continue; // ảnh lặp ở nhiều trang
                    if (p[1] > f.pageWidth * 0.8f && p[2] > f.pageHeight * 0.5f) continue; // ảnh nền phủ cả trang
                    String url = saved.get(im.getCOSObject());
                    if (url == null) {
                        BufferedImage bi = im.getImage();
                        if (bi == null || isBlank(bi)) continue;           // ảnh trắng (khung/viền do phần mềm PDF chèn)
                        bi = trimWhite(bi);                                // hình nằm giữa khung trắng lớn -> cắt sát hình
                        if (bi == null) continue;
                        imgNo++;
                        boolean jpg = "jpg".equalsIgnoreCase(im.getSuffix());
                        String name = String.format("p%03d_%d.%s", i + 1, imgNo, jpg ? "jpg" : "png");
                        if (jpg) {
                            BufferedImage rgb = new BufferedImage(bi.getWidth(), bi.getHeight(), BufferedImage.TYPE_INT_RGB);
                            rgb.getGraphics().drawImage(bi, 0, 0, java.awt.Color.WHITE, null);
                            ImageIO.write(rgb, "jpg", new File(imgDir, name));
                        } else {
                            ImageIO.write(bi, "png", new File(imgDir, name));
                        }
                        url = urlPrefix + name;
                        saved.put(im.getCOSObject(), url);
                    }
                    items.add(new Item(p[0], "{{IMG:" + url + "}}", true));
                }
                items.sort(Comparator.comparingDouble(it -> it.y));
                for (Item it : items) sb.append(it.text).append('\n');
            }
            try (Writer w = new OutputStreamWriter(new FileOutputStream(out), StandardCharsets.UTF_8)) {
                w.write(sb.toString());
            }
            System.out.println("OK pages=" + n + " images=" + imgNo);
        }
    }
}
