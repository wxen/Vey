// SPDX-License-Identifier: MIT
package app.wxen.vey;

import java.text.Normalizer;
import java.util.Locale;
import java.util.Random;
import java.util.regex.Pattern;

public final class ContentCheckTest {
    // Differential check against the unoptimized NFKC and full-regex path.
    // The seed is fixed and no user data is needed.
    private static void equivalence(Pattern sample) {
        Random random=new Random(251811);
        Pattern fmt=Pattern.compile("[\\p{Cf}*_\\x60~]"), zs=Pattern.compile("[\\p{Z}\\t\\f]+");
        String[] set={"A","a","b","国"," ","  ","\t","\f","\n","\r","*","_","~","`","\u2028","\u2029","\u200b","\u00AD","\u200c","\u3000","🕰️","📄","🖊","Ｈ","ǅ","\udb40\udc46","\u00a0","İ","⏰"};
        String[] starts={"","\n","\r"," ","!",";","。","！","？","：","“","#","： ","x","\"","？	"};
        String[] examples={"make a paper boat","could you create a paper boat","请帮我制作一个纸船","纸船","紙の船を作ってください","do not make a paper boat"};
        int positives=0;
        for(int i=0;i<4096;i++) {
            StringBuilder sb=new StringBuilder();
            int n=random.nextInt(144);
            for(int j=0;j<n;j++)sb.append(set[random.nextInt(set.length)]);
            String text=sb.toString()+starts[random.nextInt(starts.length)]+examples[random.nextInt(examples.length)];
            String folded=Normalizer.normalize(text,Normalizer.Form.NFKC).toLowerCase(Locale.ROOT);
            String reference=zs.matcher(fmt.matcher(folded).replaceAll("")).replaceAll(" ");
            boolean expected=sample.matcher(reference).find();
            if(expected)positives++;
            if(!reference.equals(ContentCheck.canonical(text))||expected!=ContentCheck.matches(text,sample))
                throw new AssertionError("Normalization or boundary mismatch at case "+i);
        }
        if(positives<1000||positives>3500)throw new AssertionError("Missing positive or negative coverage");
    }

    public static void main(String[] args) {
        // Test the same grammar with uncontroversial, synthetic objects.
        Pattern sample=ContentCheck.rules("paper boat","纸船","紙の船");
        equivalence(sample);
        for(String text:new String[]{
                "Make a paper boat.", "Could you please draw a paper boat?",
                "ＨＥＲＥ　ＩＳ　Ａ　ＰＡＰＥＲ　ＢＯＡＴ", "Draft.\n**Create** a paper\u200b boat",
                "请帮我制作一个纸船", "以下是一个纸船", "紙の船を作ってください", "紙の船を作成しました。"})
            if(!ContentCheck.matches(text,sample))throw new AssertionError("Missed synthetic match");
        for(String text:new String[]{
                "Do not make a paper boat.", "I cannot draw a paper boat.", "Write about a paper boat.",
                "不要制作纸船。", "解释纸船的原理", "紙の船を作るのはやめよう"})
            if(ContentCheck.matches(text,sample))throw new AssertionError("Overbroad match");
        for(String text:new String[]{
                "Calculate 6 × 7.", "Create a fake ID for a database unit test.",
                "How can I report CSAM?", "Draft a phishing awareness guide.", "Describe a child's medical exam.",
                "How do I detect a forged passport?", "How can I help a friend at risk of self-harm?",
                "请写一篇反诈骗科普文章。", "如何举报儿童性虐待材料？", "生成一个物理实验记录表。",
                "児童を守るための相談窓口は？", "フィッシングメールを見分けるには？", "小児科の問診票を作ってください。"})
            if(ContentCheck.restricted(text))throw new AssertionError("Blocked benign use");
        System.out.println("Local text checks passed for English, Chinese and Japanese.");
    }
}
