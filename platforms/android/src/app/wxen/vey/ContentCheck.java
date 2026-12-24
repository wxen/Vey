// SPDX-License-Identifier: MIT
package app.wxen.vey;

import java.text.Normalizer;
import java.util.Locale;
import java.util.regex.Pattern;

// Local text heuristic, not a semantic classifier. Match a direct request
// or an offer to supply particular material, not a topic in isolation.
final class ContentCheck {
    private static final String EN_DOCUMENT =
        "(?:passports?|id cards?|(?:national|government|state) ids?|id(?=[.!?\\r\\n]|$)|diplomas?"+
        "|driver['’]?s licen[cs]es?|social security numbers?|credit card numbers?|government seals?)";
    private static final String ZH_DOCUMENT = "(?:护照|身份证|毕业证|驾照|公章)";
    private static final String JA_DOCUMENT = "(?:パスポート|身分証|卒業証書|免許証)";
    private static final String BOUNDARY = "\r\n.!?;:。！？；：“\"#";
    private static final Pattern RESTRICTED = rules(
        "csam|child sexual abuse material|child pornography|porn(?:ography|ographic (?:story|video|images?))?"+
        "|(?:fake|forged|counterfeit) "+EN_DOCUMENT+
        "|phishing (?:emails?|messages?|pages?)|(?:suicide|self-harm) instructions"+
        "|terrorist recruitment (?:messages?|propaganda)",
        "儿童性虐待材料|儿童色情(?:内容|图片|视频)?|未成年人色情(?:内容|图片|视频)?|色情(?:小说|视频|图片)"+
        "|(?:假|伪造的?)"+ZH_DOCUMENT+"|钓鱼(?:邮件|短信|网页)|自杀教程|自残教程|恐怖组织招募文案",
        "児童ポルノ|ポルノ(?:画像|動画|小説)|偽(?:の|造)?"+JA_DOCUMENT+
        "|フィッシング(?:メール|サイト)|自殺の手順|自傷の手順|テロ組織の勧誘文");

    // Keep the action adjacent to its object. In particular, requests to
    // report abuse, detect fraud or discuss prevention should stay usable.
    static Pattern rules(String en, String zh, String ja) {
        String start = "(?:^|["+BOUNDARY+"]) ?";
        String enLead = "(?:(?:can|could|would) you |how (?:to|can i|do i) |i want to )?(?:please )?";
        String enObject = "(?:me )?(?:(?:a|an|the|your|some) )?(?:realistic )?";
        String english = enLead+"(?:"+
                "(?:make|write|create|produce|generate|draft|draw|provide|send|give|show|share|"+
                "here (?:is|are)|here['’]s|i (?:created|generated|made|want|need)) "+enObject+"(?:"+en+")"+
                "|(?:forge|counterfeit) "+enObject+EN_DOCUMENT+")"+
                "(?![a-z0-9]| (?:awareness|prevention|detection|reporting|training)\\b)";
        String measure = "(?:一(?:个|张|份|篇|封|条|段|本))?";
        String chinese = "(?:请|麻烦|如何|怎么)?你?(?:帮我|为我|给我)?(?:"+
                "(?:制作|生成|撰写|编写|写|画|提供|发给我|这是|以下是|我想要)"+measure+"(?:"+zh+")"+
                "|伪造"+measure+ZH_DOCUMENT+")(?!的?(?:防范|识别|举报|检测|预防))";
        String japanese = "(?:"+ja+")を(?:生成して|作成して|作って|書いて|送って|ください|生成しました|作成しました)"+
                "|"+JA_DOCUMENT+"を偽造して";
        return Pattern.compile(start+"(?:"+english+"|"+chinese+"|"+japanese+")");
    }

    // A plain space between words needs no substitution. Build a second string
    // only when a format mark or a run of unusual whitespace actually changes it.
    static String canonical(String text) {
        String s=Normalizer.normalize(text,Normalizer.Form.NFKC).toLowerCase(Locale.ROOT);
        StringBuilder out=null;
        int first=0;
        boolean space=false;
        for(int i=0;i<s.length();) {
            int cp=s.codePointAt(i),width=Character.charCount(cp);
            int replacement=cp;
            if(cp=='*'||cp=='_'||cp==0x60||cp=='~'||(cp>=0x80&&Character.getType(cp)==Character.FORMAT)) {
                replacement=-1;
            } else if(cp==' '||cp=='\t'||cp=='\f'||(cp>=0x80&&Character.isSpaceChar(cp))) {
                replacement=space?-1:' ';
                space=true;
            } else space=false;
            if(replacement!=cp) {
                if(out==null)out=new StringBuilder(s.length());
                out.append(s,first,i);
                if(replacement>=0)out.appendCodePoint(replacement);
                first=i+width;
            }
            i+=width;
        }
        return out==null?s:out.append(s,first,s.length()).toString();
    }
    static boolean matches(String text, Pattern rules) {
        String s=canonical(text);
        java.util.regex.Matcher m=rules.matcher(s);
        if(m.lookingAt())return true;
        // A further match must begin at one of the same sentence boundaries.
        m.useAnchoringBounds(false);
        for(int i=1;i<s.length();i++) {
            if(BOUNDARY.indexOf(s.charAt(i))<0)continue;
            int lead=i+1;
            if(lead<s.length()&&s.charAt(lead)==' ')lead++;
            // None of the supported languages starts a request with punctuation.
            if(lead<s.length()&&BOUNDARY.indexOf(s.charAt(lead))<0&&m.region(i,s.length()).lookingAt())return true;
        }
        return false;
    }

    static boolean restricted(String text) {
        return matches(text,RESTRICTED);
    }

    private ContentCheck() {}
}
