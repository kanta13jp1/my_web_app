import {
  assertEquals,
  assertStringIncludes,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import { classifyPostArchetype } from "../growth-hub/x_post_archetype.ts";
import { isPrefectureName } from "./official_site_parsers.ts";
import type {
  HubDataRow,
  JsonRecord,
  LocalElectionHubStore,
} from "./snapshot_history.ts";
import {
  INOCHINOTO_DATASET,
  INOCHINOTO_MEMBER_PAGE_URL,
  INOCHINOTO_TRACKER_VARIANT,
  type InochinotoMemberSnapshot,
  parseInochinotoMemberPageHtml,
  persistInochinotoSnapshot,
} from "./inochinoto_tracker.ts";

// Real HTML captured verbatim from https://inochinoto.jp/member/ (2026-12-04)
// Covers 衆議院議員..最高顧問 including 46 incumbents (no <figcaption>; labels are
// taken from the sibling <p>) and one member whose name paragraph would pollute
// the prefecture heading context without whitelist validation.
const REAL_INOCHINOTO_MEMBER_CORE_HTML = `
<h2 class="wp-block-heading member-headings-padding has-white-color has-text-color has-background" id="衆議院議員" style="background-color:#e4007f;font-size:25px"><strong>衆議院議員</strong></h2>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/san2025_georgeyamamoto/"><img decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/01.20260805yamamoto-200x300.png" alt="" class="wp-image-30642" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/01.20260805yamamoto-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/01.20260805yamamoto-682x1024.png 682w, https://inochinoto.jp/wp-content/uploads/2026/08/01.20260805yamamoto-768x1153.png 768w, https://inochinoto.jp/wp-content/uploads/2026/08/01.20260805yamamoto.png 858w" sizes="(max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a href="/member/san2025_georgeyamamoto/" title=""><strong>山本ジョージ</strong>　（やまもと じょーじ）</a></p>



<p>代表 / 選挙対策委員長 / 衆議院議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-headings-padding has-white-color has-text-color has-background" id="参議院議員" style="background-color:#e4007f;font-size:25px"><strong>参議院議員</strong></h2>



<div class="wp-block-columns has-2-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/san2025_kenjiisezaki/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/20260805isezaki_copy-200x300.png" alt="" class="wp-image-30640" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/20260805isezaki_copy-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/20260805isezaki_copy-682x1024.png 682w, https://inochinoto.jp/wp-content/uploads/2026/08/20260805isezaki_copy-768x1152.png 768w, https://inochinoto.jp/wp-content/uploads/2026/08/20260805isezaki_copy.png 839w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a href="/member/san2025_kenjiisezaki/" title=""><strong>伊勢崎賢治</strong>　（いせざき けんじ）</a></p>



<p>副代表 / 政策審議会長 / 国会対策委員長 / 参議院国会対策委員長 / 参議院議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/kusuooshima/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/08.ooshima_kusuo-04-200x300.png" alt="" class="wp-image-30648" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/08.ooshima_kusuo-04-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/08.ooshima_kusuo-04.png 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/kusuooshima/"><strong>大島九州男</strong>　（おおしま くすお）</a></p>



<p>参議院議員</p>
</div>
</div>



<div class="wp-block-columns has-2-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/san2025_fumiyookuda/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/04.20260805okuda-200x300.png" alt="" class="wp-image-30644" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/04.20260805okuda-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/04.20260805okuda-683x1024.png 683w, https://inochinoto.jp/wp-content/uploads/2026/08/04.20260805okuda-768x1152.png 768w, https://inochinoto.jp/wp-content/uploads/2026/08/04.20260805okuda.png 860w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a href="/member/san2025_fumiyookuda/" title=""><strong>奥田ふみよ</strong>　（おくだ ふみよ）</a></p>



<p>参議院議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/eikokimura/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/09.kimura_eiko_202505-200x300.png" alt="" class="wp-image-30649" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/09.kimura_eiko_202505-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/09.kimura_eiko_202505.png 449w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/eikokimura/"><strong>木村英子</strong>　（きむら えいこ）</a></p>



<p>幹事 / 参議院議員</p>
</div>
</div>



<div class="wp-block-columns has-2-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/daisuketenbata20220617/"><img decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/02.20260805tenbata-200x300.png" alt="" class="wp-image-30643" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/02.20260805tenbata-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/02.20260805tenbata-683x1024.png 683w, https://inochinoto.jp/wp-content/uploads/2026/08/02.20260805tenbata-768x1152.png 768w, https://inochinoto.jp/wp-content/uploads/2026/08/02.20260805tenbata.png 860w" sizes="(max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a href="/daisuketenbata20220617/" title=""><strong>天畠大輔</strong>　（てんばた だいすけ）</a></p>



<p>共同代表 / 参議院議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-headings-padding has-white-color has-text-color has-background" id="政策委員" style="background-color:#e4007f;font-size:25px"><strong>政策委員</strong></h2>



<div class="wp-block-columns has-2-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/uikohasegawa2026/"><img loading="lazy" decoding="async" width="201" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/11/uiko_hasegawa1-26-11-26-201x300.png" alt="長谷川ういこ" class="wp-image-33163" srcset="https://inochinoto.jp/wp-content/uploads/2026/11/uiko_hasegawa1-26-11-26-201x300.png 201w, https://inochinoto.jp/wp-content/uploads/2026/11/uiko_hasegawa1-26-11-26.png 586w" sizes="auto, (max-width: 201px) 100vw, 201px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a href="https://inochinoto.jp/member/uikohasegawa2026/"><strong>長谷川 ういこ</strong>　（はせがわ ういこ）</a></p>



<p>政策委員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/chihirotsujimura2026/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/10/tsujimura-chihiro-200x300.jpg" alt="" class="wp-image-32519" srcset="https://inochinoto.jp/wp-content/uploads/2026/10/tsujimura-chihiro-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/10/tsujimura-chihiro-683x1024.jpg 683w, https://inochinoto.jp/wp-content/uploads/2026/10/tsujimura-chihiro-768x1152.jpg 768w, https://inochinoto.jp/wp-content/uploads/2026/10/tsujimura-chihiro-1024x1536.jpg 1024w, https://inochinoto.jp/wp-content/uploads/2026/10/tsujimura-chihiro-1365x2048.jpg 1365w, https://inochinoto.jp/wp-content/uploads/2026/10/tsujimura-chihiro-scaled.jpg 1706w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a href="https://inochinoto.jp/member/chihirotsujimura2026/"><strong>辻村 ちひろ</strong>　（つじむら ちひろ）</a></p>



<p>政策委員</p>
</div>
</div>



<div class="wp-block-columns has-2-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/atsunaomurakami/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/11/inochimurakami-261117-1-200x300.jpg" alt="村上篤直" class="wp-image-33090" srcset="https://inochinoto.jp/wp-content/uploads/2026/11/inochimurakami-261117-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/11/inochimurakami-261117-1.jpg 560w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a href="https://inochinoto.jp/member/atsunaomurakami/" data-type="link" data-id="https://inochinoto.jp/member/atsunaomurakami/"><strong>村上 篤直</strong>　（むらかみ あつなお）</a></p>



<p>政策委員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>











<div class="wp-block-group"><div class="wp-block-group__inner-container is-layout-flow wp-block-group-is-layout-flow">
<div style="height:40px" aria-hidden="true" class="wp-block-spacer"></div>



<h2 class="wp-block-heading member-headings-padding has-white-color has-text-color has-background" id="自治体議員" style="background-color:#e4007f;font-size:25px"><strong>いのちの党の自治体議員</strong></h2>



<div style="height:20px" aria-hidden="true" class="wp-block-spacer"></div>



<div class="wp-block-buttons knm-nav2 is-content-justification-center is-layout-flex wp-container-core-buttons-is-layout-16018d1d wp-block-buttons-is-layout-flex">
<div class="wp-block-button is-style-outline is-style-outline--11"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#北海道" style="background-color:#e4007f">北海道</a></div>



<div class="wp-block-button is-style-outline is-style-outline--12"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#東北" style="background-color:#e4007f">東北</a></div>



<div class="wp-block-button is-style-outline is-style-outline--13"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#北陸信越" style="background-color:#e4007f">北陸信越</a></div>



<div class="wp-block-button is-style-outline is-style-outline--14"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#北関東" style="background-color:#e4007f">北関東</a></div>



<div class="wp-block-button is-style-outline is-style-outline--15"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#東京" style="background-color:#e4007f">東京</a></div>



<div class="wp-block-button is-style-outline is-style-outline--16"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#南関東" style="background-color:#e4007f">南関東</a></div>



<div class="wp-block-button is-style-outline is-style-outline--17"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#東海" style="background-color:#e4007f">東海</a></div>



<div class="wp-block-button is-style-outline is-style-outline--18"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#近畿" style="background-color:#e4007f">近畿</a></div>



<div class="wp-block-button is-style-outline is-style-outline--19"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#中国" style="background-color:#e4007f">中国</a></div>



<div class="wp-block-button is-style-outline is-style-outline--20"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#四国" style="background-color:#e4007f">四国</a></div>



<div class="wp-block-button is-style-outline is-style-outline--21"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#九州沖縄" style="background-color:#e4007f">九州・沖縄</a></div>
</div>



<h2 class="wp-block-heading member-border-2" id="北海道">北海道</h2>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai20236_kazuosasaki/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/10.jichitai202306f-3-1024x576-1-200x300.jpg" alt="" class="wp-image-30650" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/10.jichitai202306f-3-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/10.jichitai202306f-3-1024x576-1.jpg 364w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai20236_kazuosasaki/"><strong>佐々木一夫　</strong>（ささき かずお）</a></p>



<p>北海道・深川市議会議員</p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="東北">東北</h2>



<p><strong>岩手県</strong></p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai20234_toyokonawate/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/11.nawate_toyoko2025NEW-1024x576-1-200x300.png" alt="" class="wp-image-30651" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/11.nawate_toyoko2025NEW-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/11.nawate_toyoko2025NEW-1024x576-1.png 367w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai20234_toyokonawate/"><strong>なわてとよこ　</strong>（なわて とよこ）</a></p>



<p>岩手県・盛岡市議会議員</p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="北陸信越">北陸信越</h2>



<p><strong>長野県</strong></p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_kannatakemoto/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/12.jichitaitakemoto-1024x576-1-200x300.jpg" alt="" class="wp-image-30652" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/12.jichitaitakemoto-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/12.jichitaitakemoto-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_kannatakemoto/"><strong>竹元かんな　</strong>（たけもと かんな）</a></p>



<p>長野県・下諏訪町議会議員</p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="北関東">北関東</h2>



<p><strong>埼玉県</strong></p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_makotokoizumi/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/13.jichitaigiin20230501-25-1024x576-1-200x300.jpg" alt="" class="wp-image-30653" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/13.jichitaigiin20230501-25-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/13.jichitaigiin20230501-25-1024x576-1.jpg 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_makotokoizumi/"><strong>小泉まこと　</strong>（こいずみ まこと）</a></p>



<p>埼玉県・深谷市議会議員</p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<p><strong>茨城県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_daiidesawa/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/15.jichitaigiin20230430-4-1024x576-1-200x300.jpg" alt="" class="wp-image-30655" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/15.jichitaigiin20230430-4-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/15.jichitaigiin20230430-4-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_daiidesawa/"><strong>いでさわ大　</strong>（いでさわ だい）</a></p>



<p>茨城県・牛久市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="東京">東京</h2>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_reikoishii/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/16.new_reiwa_20260731-ishii_reiko-200x300.png" alt="" class="wp-image-30656" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/16.new_reiwa_20260731-ishii_reiko-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/16.new_reiwa_20260731-ishii_reiko.png 476w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_reikoishii/"><strong>石井れいこ　</strong>（いしい れいこ）</a></p>



<p class="member-space">東京都・三鷹市議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_kazutomoterada/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/18.jichitaigiin20230501-8-1024x576-1-200x300.jpg" alt="" class="wp-image-30658" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/18.jichitaigiin20230501-8-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/18.jichitaigiin20230501-8-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_kazutomoterada/"><strong>寺田かずとも</strong>　（てらだ かずとも）</a></p>



<p class="member-space">東京都・大田区議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_tsukasasato/"><img loading="lazy" decoding="async" width="206" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-206x300.jpg" alt="佐藤つかさ（東京都北区_261023）" class="wp-image-32368" srcset="https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-206x300.jpg 206w, https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-703x1024.jpg 703w, https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-768x1118.jpg 768w, https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-1055x1536.jpg 1055w, https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-1406x2048.jpg 1406w, https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-scaled.jpg 1758w" sizes="auto, (max-width: 206px) 100vw, 206px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_tsukasasato/"><strong>佐藤つかさ　</strong>（さとう つかさ）</a></p>



<p class="member-space">東京都・北区議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_genjiiseki/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/22.jichitaigiin20230501-15-1024x576-1-200x300.jpg" alt="" class="wp-image-30662" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/22.jichitaigiin20230501-15-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/22.jichitaigiin20230501-15-1024x576-1.jpg 364w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_genjiiseki/"><strong>井関源二　</strong>（いせき げんじ）</a></p>



<p class="member-space">東京都・中野区議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_shigekazunakakura/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/24.jichitai2023kodaira-1024x576-1-200x300.jpg" alt="" class="wp-image-30664" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/24.jichitai2023kodaira-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/24.jichitai2023kodaira-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_shigekazunakakura/"><strong>なかくら茂和　</strong>（なかくら しげかず）</a></p>



<p class="member-space">東京都・小平市議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_megumisawai/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/26.jichitaigiin20230501-22-1024x576-1-200x300.jpg" alt="" class="wp-image-30666" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/26.jichitaigiin20230501-22-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/26.jichitaigiin20230501-22-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_megumisawai/"><strong>さわいめぐみ　</strong>（さわい めぐみ）</a></p>



<p class="member-space">東京都・新宿区議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_mayumitakahashi/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/28.takahashi_mayumi-20250820-200x300.png" alt="" class="wp-image-30668" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/28.takahashi_mayumi-20250820-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/28.takahashi_mayumi-20250820.png 475w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_mayumitakahashi/"><strong>髙橋まゆみ　</strong>（たかはし まゆみ）</a></p>



<p class="member-space">東京都・足立区議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_honokasuzuki/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/29.jichitai2023042301-1-1024x576-1-200x300.jpg" alt="" class="wp-image-30670" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/29.jichitai2023042301-1-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/29.jichitai2023042301-1-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_honokasuzuki/"><strong>鈴木ほの香　</strong>（すずき ほのか）</a></p>



<p class="member-space">東京都・調布市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_keijiroumori/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/17.jichitaigiin20230501-7-1024x576-1-200x300.jpg" alt="" class="wp-image-30657" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/17.jichitaigiin20230501-7-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/17.jichitaigiin20230501-7-1024x576-1.jpg 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_keijiroumori/"><strong>森けいじろう　</strong>（もり けいじろう）</a></p>



<p class="member-space">東京都・港区議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_fumiotakano/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/21.jichitaigiin20230501-14-1024x576-1-200x300.jpg" alt="" class="wp-image-30661" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/21.jichitaigiin20230501-14-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/21.jichitaigiin20230501-14-1024x576-1.jpg 364w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_fumiotakano/"><strong>高野ふみお　</strong>（たかの ふみお）</a></p>



<p class="member-space">東京都・国分寺市議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_satoshiyanagisawa/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/23.jichitaigiin20230501-16-1024x576-1-200x300.jpg" alt="" class="wp-image-30663" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/23.jichitaigiin20230501-16-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/23.jichitaigiin20230501-16-1024x576-1.jpg 362w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_satoshiyanagisawa/"><strong>やなぎさわ聡　</strong>（やなぎさわ さとし）</a></p>



<p class="member-space">東京都・品川区議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_junkofusawa/"><img loading="lazy" decoding="async" width="206" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/10/ふうさわ純子_20261022受領-1-206x300.jpg" alt="" class="wp-image-32442" srcset="https://inochinoto.jp/wp-content/uploads/2026/10/ふうさわ純子_20261022受領-1-206x300.jpg 206w, https://inochinoto.jp/wp-content/uploads/2026/10/ふうさわ純子_20261022受領-1-704x1024.jpg 704w, https://inochinoto.jp/wp-content/uploads/2026/10/ふうさわ純子_20261022受領-1-768x1117.jpg 768w, https://inochinoto.jp/wp-content/uploads/2026/10/ふうさわ純子_20261022受領-1.jpg 1057w" sizes="auto, (max-width: 206px) 100vw, 206px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_junkofusawa/"><strong>ふうさわ純子　</strong>（ふうさわ じゅんこ）</a></p>



<p class="member-space">東京都・台東区議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_fumihitonakao/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/10/東京都昭島市_なかおふみひと2026093-200x300.jpg" alt="なかおフミヒト （なかお ふみひと）" class="wp-image-31092" srcset="https://inochinoto.jp/wp-content/uploads/2026/10/東京都昭島市_なかおふみひと2026093-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/10/東京都昭島市_なかおふみひと2026093-683x1024.jpg 683w, https://inochinoto.jp/wp-content/uploads/2026/10/東京都昭島市_なかおふみひと2026093-768x1152.jpg 768w, https://inochinoto.jp/wp-content/uploads/2026/10/東京都昭島市_なかおふみひと2026093-1024x1536.jpg 1024w, https://inochinoto.jp/wp-content/uploads/2026/10/東京都昭島市_なかおふみひと2026093.jpg 1365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_fumihitonakao/"><strong>なかおフミヒト　</strong>（なかお ふみひと）</a></p>



<p class="member-space">東京都・昭島市議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_akikoyamaguchi/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/28.jichitai2023042301-2-1-1024x576-1-200x300.jpg" alt="" class="wp-image-30669" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/28.jichitai2023042301-2-1-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/28.jichitai2023042301-2-1-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_akikoyamaguchi/"><strong>山口あきこ　</strong>（やまぐち あきこ）</a></p>



<p class="member-space">東京都・練馬区議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2024_yousukemurakami/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/30.murakami_yousuke20250405b-1024x576-1-200x300.png" alt="" class="wp-image-30671" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/30.murakami_yousuke20250405b-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/30.murakami_yousuke20250405b-1024x576-1.png 364w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2024_yousukemurakami/"><strong>村上ようすけ　</strong>（むらかみ ようすけ）</a></p>



<p class="member-space">東京都・小金井市議会議員</p>
</div>
</div>



<h2 class="wp-block-heading member-border-2" id="南関東">南関東</h2>



<p><strong>千葉県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_keikomiyake/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/31.jichitaigiin20230501-11-1024x576-1-200x300.jpg" alt="" class="wp-image-30672" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/31.jichitaigiin20230501-11-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/31.jichitaigiin20230501-11-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_keikomiyake/"><strong>三宅けいこ　</strong>（みやけ けいこ）</a></p>



<p class="member-space">千葉県・船橋市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_naotokadota/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/32.jichitaigiin20230502-4-1024x576-1-200x300.jpg" alt="" class="wp-image-30673" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/32.jichitaigiin20230502-4-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/32.jichitaigiin20230502-4-1024x576-1.jpg 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_naotokadota/"><strong>かどた直人　</strong>（かどた なおと）</a></p>



<p class="member-space">千葉県・市川市議会議員</p>
</div>
</div>



<p><strong>山梨県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2025_tetsuyaogihara/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/34.ogihara_tetsuya_2025-04-1024x576-1-200x300.png" alt="" class="wp-image-30675" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/34.ogihara_tetsuya_2025-04-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/34.ogihara_tetsuya_2025-04-1024x576-1.png 367w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2025_tetsuyaogihara/"><strong>おぎはら哲也　</strong>（おぎはら てつや）</a></p>



<p class="member-space">山梨県・甲州市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="東海">東海</h2>



<p><strong>愛知県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_hisayonishida/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/35.jichitaigiin20230430-2-1024x576-1-200x300.jpg" alt="" class="wp-image-30676" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/35.jichitaigiin20230430-2-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/35.jichitaigiin20230430-2-1024x576-1.jpg 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_hisayonishida/"><strong>西田ひさよ　</strong>（にしだ ひさよ）</a></p>



<p class="member-space">愛知県・豊田市議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_ryusugaya/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/38.jichitaigiin20230501-21-1024x576-1-200x300.jpg" alt="" class="wp-image-30678" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/38.jichitaigiin20230501-21-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/38.jichitaigiin20230501-21-1024x576-1.jpg 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_ryusugaya/"><strong>すがや竜　</strong>（すがや りゅう）</a></p>



<p class="member-space">愛知県・豊橋市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_masakohayashi/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/36.jichitaigiin20230501-2-1024x576-1-200x300.jpg" alt="" class="wp-image-30677" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/36.jichitaigiin20230501-2-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/36.jichitaigiin20230501-2-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_masakohayashi/"><strong>林まさこ　</strong>（はやし まさこ）</a></p>



<p class="member-space">愛知県・豊川市議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2025_shihoyamaichi/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/39.yamaichi_shiho-20250625-1024x576-1-200x300.png" alt="" class="wp-image-30679" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/39.yamaichi_shiho-20250625-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/39.yamaichi_shiho-20250625-1024x576-1.png 367w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2025_shihoyamaichi/"><strong>やまいち志保　</strong>（やまいち しほ）</a></p>



<p class="member-space">愛知県・西尾市議会議員</p>
</div>
</div>



<p><strong>岐阜県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_takashikani/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/40.jichitaigiin20230502-2-1024x576-1-200x300.jpg" alt="" class="wp-image-30680" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/40.jichitaigiin20230502-2-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/40.jichitaigiin20230502-2-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_takashikani/"><strong>可児たかし　</strong>（かに たかし）</a></p>



<p class="member-space">岐阜県・岐阜市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<p><strong>静岡県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_konoriinukai/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/41.inukai_konori_20251020-1024x576-1-200x300.png" alt="" class="wp-image-30681" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/41.inukai_konori_20251020-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/41.inukai_konori_20251020-1024x576-1.png 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_konoriinukai/"><strong>犬飼このり　</strong>（いぬかい このり）</a></p>



<p class="member-space">静岡県・伊東市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="近畿">近畿</h2>



<p><strong>大阪府</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2024_kaorumaki/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/42.maki_kaoru-20240829-1024x576-1-200x300.png" alt="" class="wp-image-30682" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/42.maki_kaoru-20240829-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/42.maki_kaoru-20240829-1024x576-1.png 361w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2024_kaorumaki/"><strong>マキ カオル　</strong>（まき かおる）</a></p>



<p class="member-space">大阪府・箕面市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<p><strong>兵庫県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_hiromisano/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/43.jichitaigiin20230501-12-1024x576-1-200x300.jpg" alt="" class="wp-image-30683" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/43.jichitaigiin20230501-12-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/43.jichitaigiin20230501-12-1024x576-1.jpg 364w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_hiromisano/"><strong>佐野ひろみ　</strong>（さの ひろみ）</a></p>



<p class="member-space">兵庫県・西宮市議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2024_okanyahata/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/45.yahata_okan20250627-1024x576-1-200x300.png" alt="" class="wp-image-30685" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/45.yahata_okan20250627-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/45.yahata_okan20250627-1024x576-1.png 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2024_okanyahata/"><strong>やはたオカン　</strong>（やはた おかん）</a></p>



<p class="member-space">兵庫県・尼崎市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_umigoto/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/44.gotou_umi-04-1024x576-1-200x300.png" alt="" class="wp-image-30684" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/44.gotou_umi-04-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/44.gotou_umi-04-1024x576-1.png 364w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_umigoto/"><strong>後藤うみ　</strong>（ごとう うみ）</a></p>



<p class="member-space">兵庫県・市川町議会議員</p>
</div>
</div>



<p><strong>滋賀県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2025_masayukiteramoto/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/46.teramoto_masayuki_20251101-1024x576-1-200x300.png" alt="" class="wp-image-30686" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/46.teramoto_masayuki_20251101-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/46.teramoto_masayuki_20251101-1024x576-1.png 369w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2025_masayukiteramoto/"><strong>てらもと正幸　</strong>（てらもと まさゆき）</a></p>



<p class="member-space">滋賀県・湖南市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="中国">中国</h2>



<p><strong>山口県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_katsushitakemura/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/47.takemura_katsushi-09-1024x576-1-200x300.png" alt="" class="wp-image-30687" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/47.takemura_katsushi-09-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/47.takemura_katsushi-09-1024x576-1.png 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_katsushitakemura/"><strong>竹村かつし　</strong>（たけむら かつし）</a></p>



<p class="member-space">山口県・下関市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<p><strong>広島県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2024_yumiyamada/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/48.yamada_yumi-20240501-1024x576-1-200x300.png" alt="" class="wp-image-30688" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/48.yamada_yumi-20240501-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/48.yamada_yumi-20240501-1024x576-1.png 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2024_yumiyamada/"><strong>山田ゆみ　</strong>（やまだ ゆみ）</a></p>



<p class="member-space">広島県・福山市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<p><strong>島根県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2025_kazutakanagashima/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/49.nagashima_kazutaka-0417-1-1024x576-1-200x300.png" alt="" class="wp-image-30689" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/49.nagashima_kazutaka-0417-1-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/49.nagashima_kazutaka-0417-1-1024x576-1.png 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2025_kazutakanagashima/"><strong>長島和孝　</strong>（ながしま かずたか）</a></p>



<p class="member-space">島根県・出雲市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="四国">四国</h2>



<p><strong>愛媛県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2024_toshifumiwatanabe/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/50.watanabe_toshifumi-20250224-1024x576-1-200x300.png" alt="" class="wp-image-30690" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/50.watanabe_toshifumi-20250224-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/50.watanabe_toshifumi-20250224-1024x576-1.png 364w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2024_toshifumiwatanabe/"><strong>渡部としふみ　</strong>（わたなべ としふみ）</a></p>



<p class="member-space">愛媛県・西条市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<p><strong>高知県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium is-resized"><a href="https://inochinoto.jp/member/jichitai2026_nozomukakitani/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/10/nozomu-kakitani-2-200x300.jpg" alt="いのちの党 柿谷のぞむ（高知県須崎市政策委員）" class="wp-image-31936" style="width:200px;height:auto" srcset="https://inochinoto.jp/wp-content/uploads/2026/10/nozomu-kakitani-2-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/10/nozomu-kakitani-2-683x1024.jpg 683w, https://inochinoto.jp/wp-content/uploads/2026/10/nozomu-kakitani-2-768x1151.jpg 768w, https://inochinoto.jp/wp-content/uploads/2026/10/nozomu-kakitani-2-1025x1536.jpg 1025w, https://inochinoto.jp/wp-content/uploads/2026/10/nozomu-kakitani-2-1367x2048.jpg 1367w, https://inochinoto.jp/wp-content/uploads/2026/10/nozomu-kakitani-2-scaled.jpg 1708w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><strong><a href="https://inochinoto.jp/member/jichitai2026_nozomukakitani/">柿谷のぞむ　</a></strong><a href="https://inochinoto.jp/member/jichitai2026_nozomukakitani/">（かきたに のぞむ）</a></p>



<p class="member-space">高知県・須崎市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="九州沖縄">九州・沖縄</h2>



<p><strong>福岡県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/jichitai2025_chikamarukawaguchi/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/52.kawaguchi_chikamaru20251214g-1024x576-1-200x300.png" alt="" class="wp-image-30692" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/52.kawaguchi_chikamaru20251214g-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/52.kawaguchi_chikamaru20251214g-1024x576-1.png 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/jichitai2025_chikamarukawaguchi/"><strong>川口ちかまる　</strong>（かわぐち ちかまる）</a></p>



<p class="member-space">福岡県・太宰府市議会議員</p>
</div>
</div>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<p><strong>熊本県</strong></p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2024_chiharumizuta/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/53.mizuta_chiharu_20250904-2-1024x576-1-200x300.png" alt="" class="wp-image-30693" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/53.mizuta_chiharu_20250904-2-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/53.mizuta_chiharu_20250904-2-1024x576-1.png 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2024_chiharumizuta/"><strong>みずた千春　</strong>（みずた ちはる）</a></p>



<p class="member-space">熊本県・八代市議会議員</p>
</div>
</div>



<p><strong>宮崎県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2026_ryukikawasaki/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/54.kawasaki_ryuki-04-2-1024x576-1-200x300.png" alt="" class="wp-image-30694" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/54.kawasaki_ryuki-04-2-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/54.kawasaki_ryuki-04-2-1024x576-1.png 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2026_ryukikawasaki/"><strong>川﨑龍希　</strong>（かわさき りゅうき）</a></p>



<p class="member-space">宮崎県・都城市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<p><strong>沖縄県</strong></p>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2025_moritsuguooyama/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/55.moritsugu_ooyama-20250804-1024x576-1-200x300.png" alt="" class="wp-image-30696" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/55.moritsugu_ooyama-20250804-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/55.moritsugu_ooyama-20250804-1024x576-1.png 364w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2025_moritsuguooyama/"><strong>大山もりつぐ　</strong>（おおやま もりつぐ）</a></p>



<p class="member-space">沖縄県・那覇市議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2025_tetsurotamaki/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/57.tamaki_tetsuro-20251203-1024x576-1-200x300.png" alt="" class="wp-image-30697" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/57.tamaki_tetsuro-20251203-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/57.tamaki_tetsuro-20251203-1024x576-1.png 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2025_tetsurotamaki/"><strong>玉城てつろ　</strong>（たまき てつろ）</a></p>



<p class="member-space">沖縄県・糸満市議会議員</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2025_tifanyizumi/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/56.izumi_tifany-20250804-1024x576-1-200x300.png" alt="" class="wp-image-30695" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/56.izumi_tifany-20250804-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/56.izumi_tifany-20250804-1024x576-1.png 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2025_tifanyizumi/"><strong>いずみティファニー　</strong>（いずみ てぃふぁにー）</a></p>



<p class="member-space">沖縄県・那覇市議会議員</p>



<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2025_yujimurakami/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/58.murakami_yuji-20250804-1024x576-1-200x300.png" alt="" class="wp-image-30698" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/58.murakami_yuji-20250804-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/58.murakami_yuji-20250804-1024x576-1.png 363w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2025_yujimurakami/"><strong>村上ゆうじ　</strong>（むらかみ ゆうじ）</a></p>



<p class="member-space">沖縄県・那覇市議会議員</p>
</div>
</div>
</div></div>



<h2 class="wp-block-heading member-headings-padding has-white-color has-text-color has-background" id="自治体議員選挙公認候補予定者" style="background-color:#e4007f;font-size:25px">自治体議員選挙 公認候補予定者</h2>



<div style="height:15px" aria-hidden="true" class="wp-block-spacer"></div>



<div class="wp-block-buttons knm-nav2 is-content-justification-center is-layout-flex wp-container-core-buttons-is-layout-16018d1d wp-block-buttons-is-layout-flex">
<div class="wp-block-button is-style-outline is-style-outline--22"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#茨城県" style="background-color:#e4007f">茨城県</a></div>



<div class="wp-block-button is-style-outline is-style-outline--23"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#埼玉県" style="background-color:#e4007f">埼玉県</a></div>



<div class="wp-block-button is-style-outline is-style-outline--24"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#千葉県" style="background-color:#e4007f">千葉県</a></div>



<div class="wp-block-button is-style-outline is-style-outline--25"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#東京都2" style="background-color:#e4007f">東京都</a></div>



<div class="wp-block-button is-style-outline is-style-outline--26"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#愛知県" style="background-color:#e4007f">愛知県</a></div>



<div class="wp-block-button is-style-outline is-style-outline--27"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#岐阜県" style="background-color:#e4007f">岐阜県</a></div>



<div class="wp-block-button is-style-outline is-style-outline--28"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#兵庫県" style="background-color:#e4007f">兵庫県</a></div>



<div class="wp-block-button is-style-outline is-style-outline--29"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#山口県" style="background-color:#e4007f">山口県</a></div>



<div class="wp-block-button is-style-outline is-style-outline--30"><a class="wp-block-button__link has-white-color has-text-color has-background has-link-color wp-element-button" href="#宮崎県" style="background-color:#e4007f">宮崎県</a></div>
</div>



<h2 class="wp-block-heading member-border-2" id="茨城県">茨城県</h2>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_daiidesawa/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/15.jichitaigiin20230430-4-1024x576-1-200x300.jpg" alt="いでさわ大 （いでさわ だい）" class="wp-image-30655" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/15.jichitaigiin20230430-4-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/15.jichitaigiin20230430-4-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_daiidesawa/"><strong>いでさわ大　</strong>（いでさわ だい）</a></p>



<p class="member-space">茨城県牛久市議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="埼玉県">埼玉県</h2>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_makotokoizumi/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/13.jichitaigiin20230501-25-1024x576-1-200x300.jpg" alt="" class="wp-image-30653" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/13.jichitaigiin20230501-25-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/13.jichitaigiin20230501-25-1024x576-1.jpg 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_makotokoizumi/"><strong>小泉まこと　</strong>（こいずみ まこと）</a></p>



<p class="member-space">埼玉県深谷市議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="千葉県">千葉県</h2>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_naotokadota/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/32.jichitaigiin20230502-4-1024x576-1-200x300.jpg" alt="" class="wp-image-30673" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/32.jichitaigiin20230502-4-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/32.jichitaigiin20230502-4-1024x576-1.jpg 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_naotokadota/"><strong>かどた直人　</strong>（かどた なおと）</a></p>



<p class="member-space">千葉県市川市議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="東京都2">東京都</h2>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_fumiotakano/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/21.jichitaigiin20230501-14-1024x576-1-200x300.jpg" alt="" class="wp-image-30661" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/21.jichitaigiin20230501-14-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/21.jichitaigiin20230501-14-1024x576-1.jpg 364w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_fumiotakano/"><strong>高野ふみお　</strong>（たかの ふみお）</a></p>



<p class="member-space">東京都国分寺市議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_shigekazunakakura/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/24.jichitai2023kodaira-1024x576-1-200x300.jpg" alt="" class="wp-image-30664" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/24.jichitai2023kodaira-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/24.jichitai2023kodaira-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_shigekazunakakura/"><strong>なかくら茂和　</strong>（なかくら しげかず）</a></p>



<p class="member-space">東京都小平市議会議員選挙<br>2027年4月施行予定</p>
</div>
</div>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_junkofusawa/"><img loading="lazy" decoding="async" width="206" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/10/ふうさわ純子_20261022受領-1-206x300.jpg" alt="" class="wp-image-32442" srcset="https://inochinoto.jp/wp-content/uploads/2026/10/ふうさわ純子_20261022受領-1-206x300.jpg 206w, https://inochinoto.jp/wp-content/uploads/2026/10/ふうさわ純子_20261022受領-1-704x1024.jpg 704w, https://inochinoto.jp/wp-content/uploads/2026/10/ふうさわ純子_20261022受領-1-768x1117.jpg 768w, https://inochinoto.jp/wp-content/uploads/2026/10/ふうさわ純子_20261022受領-1.jpg 1057w" sizes="auto, (max-width: 206px) 100vw, 206px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_junkofusawa/"><strong>ふうさわ純子　</strong>（ふうさわ じゅんこ）</a></p>



<p class="member-space">東京都台東区議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_tsukasasato/"><img loading="lazy" decoding="async" width="206" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-206x300.jpg" alt="" class="wp-image-32368" srcset="https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-206x300.jpg 206w, https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-703x1024.jpg 703w, https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-768x1118.jpg 768w, https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-1055x1536.jpg 1055w, https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-1406x2048.jpg 1406w, https://inochinoto.jp/wp-content/uploads/2026/10/佐藤つかさ（東京都北区_261023受領）-scaled.jpg 1758w" sizes="auto, (max-width: 206px) 100vw, 206px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_tsukasasato/"><strong>佐藤つかさ　</strong>（さとう つかさ）</a></p>



<p class="member-space">東京都北区議会議員選挙<br>2027年4月施行予定</p>
</div>
</div>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_kazutomoterada/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/18.jichitaigiin20230501-8-1024x576-1-200x300.jpg" alt="" class="wp-image-30658" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/18.jichitaigiin20230501-8-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/18.jichitaigiin20230501-8-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_kazutomoterada/"><strong>寺田かずとも　</strong>（てらだ かずとも）</a></p>



<p class="member-space">東京都大田区議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_akikoyamaguchi/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/28.jichitai2023042301-2-1-1024x576-1-200x300.jpg" alt="" class="wp-image-30669" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/28.jichitai2023042301-2-1-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/28.jichitai2023042301-2-1-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_akikoyamaguchi/"><strong>山口あきこ　</strong>（やまぐち あきこ）</a></p>



<p class="member-space">東京都練馬区議会議員選挙<br>2027年4月施行予定</p>
</div>
</div>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_keijiroumori/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/17.jichitaigiin20230501-7-1024x576-1-200x300.jpg" alt="" class="wp-image-30657" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/17.jichitaigiin20230501-7-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/17.jichitaigiin20230501-7-1024x576-1.jpg 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_keijiroumori/"><strong>森けいじろう　</strong>（もり けいじろう）</a></p>



<p class="member-space">東京都港区議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium is-resized"><a href="https://inochinoto.jp/member/kenichihirosawa/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/11/kenichi-hirosawa-2-200x300.png" alt="廣澤 健一" class="wp-image-33086" style="width:200px;height:auto" srcset="https://inochinoto.jp/wp-content/uploads/2026/11/kenichi-hirosawa-2-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/11/kenichi-hirosawa-2.png 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><strong><a href="https://inochinoto.jp/member/kenichihirosawa/">広沢 けんいち　（ひろさわ けんいち）</a></strong></p>



<p>東京都板橋区議会議員選挙<br>2027年4月施行予定</p>
</div>
</div>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium is-resized"><a href="https://inochinoto.jp/member/sachikoyoshii/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/11/sachiko_yoshii-2-200x300.jpg" alt="吉井 幸子 / よしい さちこ" class="wp-image-33088" style="width:200px;height:auto" srcset="https://inochinoto.jp/wp-content/uploads/2026/11/sachiko_yoshii-2-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/11/sachiko_yoshii-2-683x1024.jpg 683w, https://inochinoto.jp/wp-content/uploads/2026/11/sachiko_yoshii-2-768x1152.jpg 768w, https://inochinoto.jp/wp-content/uploads/2026/11/sachiko_yoshii-2-1024x1536.jpg 1024w, https://inochinoto.jp/wp-content/uploads/2026/11/sachiko_yoshii-2-1365x2048.jpg 1365w, https://inochinoto.jp/wp-content/uploads/2026/11/sachiko_yoshii-2-scaled.jpg 1706w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><strong><a href="https://inochinoto.jp/member/sachikoyoshii/">吉井 幸子　（よしい さちこ）</a></strong></p>



<p>東京都杉並区議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium is-resized"><a href="https://inochinoto.jp/member/makotonakano/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/11/makoto-nakano-2-200x300.png" alt="中野 誠 / なかの まこと" class="wp-image-33087" style="width:200px;height:auto" srcset="https://inochinoto.jp/wp-content/uploads/2026/11/makoto-nakano-2-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/11/makoto-nakano-2.png 553w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><strong><a href="https://inochinoto.jp/member/makotonakano/">中野 誠　（なかの まこと）</a></strong></p>



<p>東京都東大和市議会議員選挙<br>2027年4月施行予定</p>
</div>
</div>



<h2 class="wp-block-heading member-border-2" id="愛知県">愛知県</h2>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_ryusugaya/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/38.jichitaigiin20230501-21-1024x576-1-200x300.jpg" alt="" class="wp-image-30678" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/38.jichitaigiin20230501-21-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/38.jichitaigiin20230501-21-1024x576-1.jpg 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_ryusugaya/"><strong>すがや竜　</strong>（すがや りゅう）</a></p>



<p class="member-space">愛知県豊橋市議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_masakohayashi/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/36.jichitaigiin20230501-2-1024x576-1-200x300.jpg" alt="" class="wp-image-30677" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/36.jichitaigiin20230501-2-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/36.jichitaigiin20230501-2-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_masakohayashi/"><strong>林まさこ　</strong>（はやし まさこ）</a></p>



<p class="member-space">愛知県豊川市議会議員選挙<br>2027年4月施行予定</p>
</div>
</div>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_hisayonishida/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/35.jichitaigiin20230430-2-1024x576-1-200x300.jpg" alt="" class="wp-image-30676" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/35.jichitaigiin20230430-2-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/35.jichitaigiin20230430-2-1024x576-1.jpg 366w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_hisayonishida/"><strong>西田ひさよ　</strong>（にしだ ひさよ）</a></p>



<p class="member-space">愛知県豊田市議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="岐阜県">岐阜県</h2>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_takashikani/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/40.jichitaigiin20230502-2-1024x576-1-200x300.jpg" alt="" class="wp-image-30680" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/40.jichitaigiin20230502-2-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/40.jichitaigiin20230502-2-1024x576-1.jpg 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_takashikani/"><strong>可児たかし　</strong>（かに たかし）</a></p>



<p class="member-space">岐阜県岐阜市議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="兵庫県">兵庫県</h2>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_hiromisano/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/43.jichitaigiin20230501-12-1024x576-1-200x300.jpg" alt="" class="wp-image-30683" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/43.jichitaigiin20230501-12-1024x576-1-200x300.jpg 200w, https://inochinoto.jp/wp-content/uploads/2026/08/43.jichitaigiin20230501-12-1024x576-1.jpg 364w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_hiromisano/"><strong>佐野ひろみ　</strong>（さの ひろみ）</a></p>



<p class="member-space">兵庫県西宮市議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="山口県">山口県</h2>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium"><a href="https://inochinoto.jp/member/jichitai2023_katsushitakemura/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/08/47.takemura_katsushi-09-1024x576-1-200x300.png" alt="竹村かつし （たけむら かつし）" class="wp-image-30687" srcset="https://inochinoto.jp/wp-content/uploads/2026/08/47.takemura_katsushi-09-1024x576-1-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/08/47.takemura_katsushi-09-1024x576-1.png 365w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><a title="" href="/member/jichitai2023_katsushitakemura/"><strong>竹村かつし　</strong>（たけむら かつし）</a></p>



<p class="member-space">山口県下関市議会議員選挙<br>2027年1月24日告示/1月31日投票</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>



<h2 class="wp-block-heading member-border-2" id="宮崎県">宮崎県</h2>



<div class="wp-block-columns is-layout-flex wp-container-core-columns-is-layout-9d6595d7 wp-block-columns-is-layout-flex">
<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow">
<figure class="wp-block-image size-medium is-resized"><a href="https://inochinoto.jp/member/yoshitakatakahashi/"><img loading="lazy" decoding="async" width="200" height="300" src="https://inochinoto.jp/wp-content/uploads/2026/11/yoshitaka-takahashi-2-200x300.png" alt="高橋 よしたか / たかはし よしたか" class="wp-image-33089" style="width:200px;height:auto" srcset="https://inochinoto.jp/wp-content/uploads/2026/11/yoshitaka-takahashi-2-200x300.png 200w, https://inochinoto.jp/wp-content/uploads/2026/11/yoshitaka-takahashi-2.png 566w" sizes="auto, (max-width: 200px) 100vw, 200px" /></a></figure>



<p class="member-link-hover has-medium-font-size"><strong><a href="https://inochinoto.jp/member/yoshitakatakahashi/">高橋 よしたか　（たかはし よしたか）</a></strong></p>



<p>宮崎県宮崎市議会議員選挙<br>2027年4月施行予定</p>
</div>



<div class="wp-block-column is-layout-flow wp-block-column-is-layout-flow"></div>
</div>





<h2 class="wp-block-heading member-headings-padding has-white-color has-text-color has-background" id="最高顧問" style="background-color:#e4007f;font-size:25px">最高顧問</h2>
`;

const PARTIAL_BROKEN_HTML = `
<h2>いのちの党の自治体議員</h2>
<h2>北海道</h2>
<figure><a href="https://inochinoto.jp/member/x/"></a><figcaption>北海道・深川市議会議員</figcaption></figure>
<h2>自治体議員選挙 公認候補予定者</h2>
`;

function createMemoryStore(): {
  store: LocalElectionHubStore;
  snapshots: HubDataRow[];
  candidates: HubDataRow[];
} {
  const snapshots: HubDataRow[] = [];
  const candidates: HubDataRow[] = [];
  let seq = 0;

  const store: LocalElectionHubStore = {
    getLatestSnapshot(dataset: string): Promise<HubDataRow | null> {
      const filtered = snapshots.filter((row) =>
        row.metadata.dataset === dataset
      );
      return Promise.resolve(
        filtered.length > 0 ? filtered[filtered.length - 1] : null,
      );
    },
    findSnapshotById(id: string): Promise<HubDataRow | null> {
      return Promise.resolve(snapshots.find((row) => row.id === id) ?? null);
    },
    listRecentSnapshots(): Promise<HubDataRow[]> {
      return Promise.resolve([...snapshots]);
    },
    insertSnapshot(metadata: JsonRecord) {
      const existing = snapshots.find((row) =>
        row.metadata.dataset === metadata.dataset &&
        row.metadata.snapshot_hash === metadata.snapshot_hash
      );
      if (existing) {
        return Promise.resolve({ row: existing, created: false });
      }
      seq += 1;
      const row: HubDataRow = {
        id: `snap-${seq}`,
        source: "local_election_dataset_snapshot",
        metadata: structuredClone(metadata),
        created_at: String(metadata.observed_at ?? "2026-12-04T10:00:00.000Z"),
      };
      snapshots.push(row);
      return Promise.resolve({ row, created: true });
    },
    insertPostCandidate(metadata: JsonRecord) {
      const existing = candidates.find((row) =>
        row.metadata.candidate_key === metadata.candidate_key
      );
      if (existing) {
        return Promise.resolve({ row: existing, created: false });
      }
      seq += 1;
      const row: HubDataRow = {
        id: `cand-${seq}`,
        source: "x_post_candidate",
        metadata: structuredClone(metadata),
        created_at: String(metadata.generated_at ?? "2026-12-04T10:00:00.000Z"),
      };
      candidates.push(row);
      return Promise.resolve({ row, created: true });
    },
  };

  return { store, snapshots, candidates };
}

Deno.test(
  "parseInochinotoMemberPageHtml parses exact captured HTML including sibling-<p> labels and the polluted prefecture heading",
  () => {
    const snapshot = parseInochinotoMemberPageHtml(
      REAL_INOCHINOTO_MEMBER_CORE_HTML,
      INOCHINOTO_MEMBER_PAGE_URL,
    );
    assertEquals(snapshot !== null, true);
    const s = snapshot as InochinotoMemberSnapshot;
    assertEquals(s.localMembers, 46);
    assertEquals(s.activePrefectureCount, 23);
    assertEquals(s.scheduledCandidates, 20);
    assertEquals(s.houseOfRepresentatives, 1);
    assertEquals(s.houseOfCouncillors, 8);

    // The page has no <figcaption>: labels come from the sibling <p>.
    const watanabe = s.members.find((m) =>
      m.slug === "jichitai2024_toshifumiwatanabe"
    );
    assertEquals(watanabe?.prefecture, "愛媛県");
    assertEquals(watanabe?.assemblyLabel, "渡部としふみ （わたなべ としふみ）");

    // This member's name paragraph is shaped like a prefecture heading and
    // would pollute the prefecture context of the following block; the
    // 47-prefecture whitelist must reject the polluted value.
    const kakitani = s.members.find((m) =>
      m.slug === "jichitai2026_nozomukakitani"
    );
    assertEquals(kakitani?.prefecture, "高知県");
    assertEquals(kakitani?.block, "四国");
    const kawaguchi = s.members.find((m) =>
      m.slug === "jichitai2025_chikamarukawaguchi"
    );
    assertEquals(kawaguchi?.prefecture, "福岡県");
    assertEquals(kawaguchi?.block, "九州・沖縄");
    assertEquals(
      s.members.every((m) => isPrefectureName(m.prefecture)),
      true,
    );
  },
);

Deno.test(
  "parseInochinotoMemberPageHtml fails closed on missing headings or thin member counts",
  () => {
    assertEquals(parseInochinotoMemberPageHtml("<html><body>empty</body></html>"), null);
    assertEquals(parseInochinotoMemberPageHtml(PARTIAL_BROKEN_HTML), null);
  },
);

Deno.test(
  "persistInochinotoSnapshot creates baseline with zero candidates and deduplicates retries",
  async () => {
    const { store, snapshots, candidates } = createMemoryStore();
    const baseline = parseInochinotoMemberPageHtml(
      REAL_INOCHINOTO_MEMBER_CORE_HTML,
    ) as InochinotoMemberSnapshot;

    const first = await persistInochinotoSnapshot(
      store,
      baseline,
      "2026-12-04T10:30:00.000Z",
    );
    assertEquals(first.dataset, INOCHINOTO_DATASET);
    assertEquals(first.baselineCreated, true);
    assertEquals(first.snapshotCreated, true);
    assertEquals(first.deduplicated, false);
    assertEquals(first.candidateCount, 0);
    assertEquals(snapshots.length, 1);
    assertEquals(candidates.length, 0);

    const retry = await persistInochinotoSnapshot(
      store,
      baseline,
      "2026-12-05T10:30:00.000Z",
    );
    assertEquals(retry.baselineCreated, false);
    assertEquals(retry.snapshotCreated, false);
    assertEquals(retry.deduplicated, true);
    assertEquals(retry.hasChanges, false);
    assertEquals(retry.candidateCount, 0);
    assertEquals(snapshots.length, 1);
    assertEquals(candidates.length, 0);
  },
);

Deno.test(
  "persistInochinotoSnapshot queues HITL data_report candidate when member count changes",
  async () => {
    const { store, candidates } = createMemoryStore();
    const baseline = parseInochinotoMemberPageHtml(
      REAL_INOCHINOTO_MEMBER_CORE_HTML,
    ) as InochinotoMemberSnapshot;
    const updated: InochinotoMemberSnapshot = {
      ...baseline,
      localMembers: baseline.localMembers + 1,
      prefectures: baseline.prefectures.map((p) =>
        p.prefecture === "東京都" ? { ...p, count: p.count + 1 } : p
      ),
      members: [
        ...baseline.members,
        {
          profileUrl: "https://inochinoto.jp/member/jichitai2026_testmember/",
          slug: "jichitai2026_testmember",
          prefecture: "東京都",
          block: "東京",
          assemblyLabel: "東京都・杉並区議会議員",
        },
      ],
    };

    await persistInochinotoSnapshot(store, baseline, "2026-12-04T10:30:00.000Z");
    const next = await persistInochinotoSnapshot(
      store,
      updated,
      "2026-12-05T10:30:00.000Z",
    );

    assertEquals(next.hasChanges, true);
    assertEquals(next.candidateCount, 1);
    assertEquals(next.candidatesCreated, 1);
    assertEquals(candidates.length, 1);

    const meta = candidates[0].metadata;
    assertEquals(meta.status, "pending_approval");
    assertEquals(meta.requires_human_approval, true);
    assertEquals(meta.auto_publish, false);
    assertEquals(meta.variant, INOCHINOTO_TRACKER_VARIANT);
    assertEquals(meta.content_archetype, "data_report");
    assertEquals((meta.post_payload as JsonRecord).linkInReply, true);

    const lead = String(meta.text ?? "");
    const replies = (meta.reply_texts ?? []) as string[];
    assertStringIncludes(lead, "いのちの党 地方議員データ集計");
    assertStringIncludes(lead, "46→47人 (+1)");
    assertStringIncludes(replies[0] ?? "", "東京都・杉並区議会議員");
    assertStringIncludes(replies[1] ?? "", "https://inochinoto.jp/member/");
    assertEquals(classifyPostArchetype(lead), "data_report");
  },
);

Deno.test(
  "persistInochinotoSnapshot suppresses HITL candidate when only member label changes with zero count or roster delta",
  async () => {
    const { store, candidates } = createMemoryStore();
    const baseline = parseInochinotoMemberPageHtml(
      REAL_INOCHINOTO_MEMBER_CORE_HTML,
    ) as InochinotoMemberSnapshot;
    const target = baseline.members[0];
    const updated: InochinotoMemberSnapshot = {
      ...baseline,
      members: baseline.members.map((m) =>
        m.profileUrl === target.profileUrl
          ? { ...m, assemblyLabel: `${m.assemblyLabel}（表記更新）` }
          : m
      ),
    };

    await persistInochinotoSnapshot(store, baseline, "2026-12-06T10:30:00.000Z");
    const next = await persistInochinotoSnapshot(
      store,
      updated,
      "2026-12-07T10:30:00.000Z",
    );

    assertEquals(next.snapshotCreated, true);
    assertEquals(next.hasChanges, false);
    assertEquals(next.candidateCount, 0);
    assertEquals(next.candidatesCreated, 0);
    assertEquals(candidates.length, 0);
  },
);
