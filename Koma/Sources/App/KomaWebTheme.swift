import Foundation

/// Koma 漫画模块统一前端主题样式（单一数据源）：
/// 1. 在 PageLoader.rewrite() 阶段直接写入 HTML <head>，确保 WebKit 首帧渲染前即生效（零闪屏）；
/// 2. 同时在 WKUserScript(.atDocumentStart) 注入，覆盖站内点击跳转等绕过 PageLoader 的导航；
/// 3. 彻底隐藏原站冗余导航、搜索框、分类栏、排行角标及默认空态图，替换为 Koma 品牌空态。
enum KomaWebTheme {
    static let lightLogoDataURI = "data:image/png;base64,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"
    static let darkLogoDataURI = "data:image/png;base64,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"

    static let nativeTopChromeHideCSS = """
    .nav-box,.classify-nav,.search-form{display:none!important;visibility:hidden!important;height:0!important;overflow:hidden!important;margin:0!important;padding:0!important;}
    .index,.classify,.search{margin-top:4px!important;}
    """

    /// 搜索页由原生 searchResultHeaderView 提供返回与关键词展示，隐藏网页自带的固定 .home-menu 防止遮挡首行封面
    static let searchPageHideHeaderCSS = """
    .home-menu,.home-menu.white,.pure-menu-fixed{display:none!important;visibility:hidden!important;height:0!important;overflow:hidden!important;margin:0!important;padding:0!important;}
    .search,.search .l-content,.search .classify-items{margin-top:0!important;padding-top:4px!important;}
    """

    static let monoThemeCSS = """
    :root{color-scheme:light dark;--default-color:#111111;--link-hover-color:#111111;--main-title-color:#111111;--sub-title-color:#666666;--default-button-color:#111111;--ads-bg-color:#ffffff;}
    html,body{background-color:#ffffff!important;color:#111111!important;}
    .bzmh-nav,.app-ad,.ad-slot,.interstitial-ad,#splash-ad,.ytcn-ad,.rewarded-video,.float-ad,.comics-card__badge,.bzmh-p1-state-mascot{display:none!important;visibility:hidden!important;}
    .comics-card__poster,.comics-card__poster .img-box{background-color:#f2f2f5!important;background-image:url("\(lightLogoDataURI)")!important;background-position:center center!important;background-repeat:no-repeat!important;background-size:48% auto!important;}
    .comics-card__info .last_chapter{color:#666666!important;}
    .dialog__confirm,.home-menu .pure-menu-heading{color:#111111!important;}
    .van-switch--on{background:#111111!important;}
    .bookshelf .comic-continue .icon{fill:#111111!important;}
    .bzmh-p1-continue-card{background:#f5f5f7!important;color:#111111!important;border:1px solid rgba(0,0,0,.08)!important;box-shadow:0 4px 16px rgba(0,0,0,.06)!important;}
    .bzmh-p1-continue-tag{color:#111111!important;}
    .bzmh-p1-continue-dot{background:#111111!important;box-shadow:none!important;}
    .bzmh-p1-continue-hide{color:#666666!important;}
    .bzmh-p1-continue-card h3,.bzmh-p1-continue-card h4,.bzmh-p1-continue-title,.bzmh-p1-continue-name{color:#111111!important;}
    .bzmh-p1-continue-sub,.bzmh-p1-continue-status,.bzmh-p1-continue-meta,.bzmh-p1-continue-desc{color:#666666!important;}
    .bzmh-p1-continue-btn,.bzmh-p1-continue-btn.is-caughtup{background:#111111!important;color:#ffffff!important;border:1px solid #111111!important;box-shadow:none!important;}
    .comics-detail .tag-list .tag,.comics-detail .tag-list span{background:#f2f2f5!important;color:#111111!important;border-color:rgba(0,0,0,.08)!important;}
    .comics-detail .tag-list .tag:first-child,.comics-detail .tag-list span:first-child{background:rgba(14,165,233,.12)!important;color:#0284c7!important;border-color:rgba(14,165,233,.24)!important;}
    .comics-detail__info a{color:#111111!important;font-weight:600!important;}
    .comics-detail__info em{color:#666666!important;}
    #bzmh-detail-read-btn,.bzmh-p1-detail-read-btn{background:#111111!important;color:#ffffff!important;border:1px solid #111111!important;box-shadow:none!important;}
    #bzmh-detail-fav-btn,.comics-detail .add_bookshelf{background:#f2f2f5!important;color:#111111!important;border:1px solid rgba(0,0,0,.16)!important;box-shadow:none!important;}
    #bzmh-detail-fav-btn.is-favorited,#bzmh-detail-fav-btn[data-favorited="1"]{background:#f2f2f5!important;color:#111111!important;border:1.5px solid #111111!important;}
    #bzmh-detail-fav-btn i,#bzmh-detail-fav-btn svg,#bzmh-detail-fav-btn .bzmh-fav-label{color:#111111!important;fill:#111111!important;stroke:#111111!important;}
    .bzmh-p1-lastread-locate{background:transparent!important;color:#111111!important;border:1px solid rgba(0,0,0,.24)!important;}
    .bzmh-p1-lastread-text{color:#666666!important;}
    .l-box h3::before,.l-box h3:before,.section-title::before,.section-title:before,.comics-detail .section-title::before{background:#111111!important;background-color:#111111!important;}
    .comics-chapters__item.is-lastread,.comics-chapters__item.is-current,.comics-chapters__item.active{background:#111111!important;color:#ffffff!important;border-color:#111111!important;}
    #bzmh-search-state{background:transparent!important;border:0!important;padding:0!important;}
    .bzmh-p1-state-card{background:transparent!important;border:0!important;box-shadow:none!important;padding:160px 28px 40px!important;text-align:center!important;display:flex!important;flex-direction:column!important;align-items:center!important;justify-content:center!important;}
    .bzmh-p1-state-card::before{display:none!important;content:none!important;}
    .bzmh-p1-state-title{font-size:17px!important;font-weight:700!important;color:#111111!important;margin:0 0 8px!important;letter-spacing:-.2px!important;}
    .bzmh-p1-state-desc{font-size:13.5px!important;line-height:1.55!important;color:#666666!important;margin:0 0 22px!important;max-width:260px!important;}
    .bzmh-p1-state-btn{height:40px!important;padding:0 24px!important;border-radius:999px!important;background:#111111!important;color:#ffffff!important;border:0!important;box-shadow:none!important;font-size:14px!important;font-weight:600!important;cursor:pointer!important;}
    .bzmh-p1-state-btn:active{opacity:.78!important;transform:scale(.97)!important;}
    @media (prefers-color-scheme: dark){
      :root{--default-color:#ffffff;--link-hover-color:#ffffff;--main-title-color:#ffffff;--sub-title-color:#a1a1aa;--default-button-color:#ffffff;--ads-bg-color:#000000;}
      html,body,#__nuxt,#__layout,.l-content,.l-box,.header,.home-menu,.home-menu.white,.pure-menu,.nav-box,.classify-nav,.comics-detail,.comics-detail__info,.pure-g,.pure-u-1,.search{background-color:#000000!important;color:#ffffff!important;}
      .home-menu,.home-menu.white{background:#000000!important;box-shadow:none!important;}
      .de-info__box{background:#161618!important;color:#ffffff!important;border:1px solid rgba(255,255,255,.10)!important;box-shadow:0 8px 28px rgba(0,0,0,.55)!important;}
      .de-info__box .comics-detail__info,.de-info__box .pure-u-1-1{background-color:transparent!important;}
      body a,body span,body p,body h1,body h2,body h3,body h4,body li,body div{border-color:rgba(255,255,255,.14);}
      .comics-card__title,.comics-detail__title,.section-title,.comics-detail .section-title,.classify-nav .title,.classify-nav .item,.nav-box .nav li span,.dialog__header,.l-box h3{color:#ffffff!important;}
      .comics-detail .section-title,.section-title{border-bottom-color:rgba(255,255,255,.12)!important;}
      .comics-card__info,.comics-card__info .last_chapter,.comics-detail__desc,.comics-detail__author,.comics-detail__info em,.loading_more,.bzmh-p1-lastread-text{color:#a1a1aa!important;}
      .comics-detail__info a{color:#ffffff!important;font-weight:600!important;}
      .comics-detail .tag-list .tag,.comics-detail .tag-list span{background:#262629!important;color:#ffffff!important;border-color:rgba(255,255,255,.12)!important;}
      .comics-detail .tag-list .tag:first-child,.comics-detail .tag-list span:first-child{background:rgba(56,189,248,.22)!important;color:#bae6fd!important;border-color:rgba(125,211,252,.25)!important;}
      .comics-chapters__item,.dialog,.popup,.search-input,input[type="text"],input[type="search"]{background-color:#161618!important;color:#ffffff!important;border-color:rgba(255,255,255,.16)!important;}
      .comics-card__poster,.comics-card__poster .img-box{background-color:#1c1c1e!important;background-image:url("\(darkLogoDataURI)")!important;background-position:center center!important;background-repeat:no-repeat!important;background-size:48% auto!important;}
      .dialog__confirm,.home-menu .pure-menu-heading{color:#ffffff!important;}
      .van-switch--on{background:#ffffff!important;}
      .bookshelf .comic-continue .icon{fill:#ffffff!important;}
      .bzmh-p1-continue-card{background:#161618!important;color:#ffffff!important;border:1px solid rgba(255,255,255,.12)!important;box-shadow:none!important;}
      .bzmh-p1-continue-tag{color:#ffffff!important;}
      .bzmh-p1-continue-dot{background:#ffffff!important;}
      .bzmh-p1-continue-hide,.bzmh-p1-continue-sub,.bzmh-p1-continue-status,.bzmh-p1-continue-meta,.bzmh-p1-continue-desc{color:#a1a1aa!important;}
      .bzmh-p1-continue-card h3,.bzmh-p1-continue-card h4,.bzmh-p1-continue-title,.bzmh-p1-continue-name{color:#ffffff!important;}
      .bzmh-p1-continue-btn,.bzmh-p1-continue-btn.is-caughtup{background:#ffffff!important;color:#111111!important;border:1px solid #ffffff!important;}
      #bzmh-detail-read-btn,.bzmh-p1-detail-read-btn{background:#ffffff!important;color:#111111!important;border:1px solid #ffffff!important;}
      #bzmh-detail-fav-btn,.comics-detail .add_bookshelf{background:#262629!important;color:#ffffff!important;border:1px solid rgba(255,255,255,.22)!important;}
      #bzmh-detail-fav-btn.is-favorited,#bzmh-detail-fav-btn[data-favorited="1"]{background:#262629!important;color:#ffffff!important;border:1.5px solid #ffffff!important;}
      #bzmh-detail-fav-btn i,#bzmh-detail-fav-btn svg,#bzmh-detail-fav-btn .bzmh-fav-label{color:#ffffff!important;fill:#ffffff!important;stroke:#ffffff!important;}
      .bzmh-p1-lastread-locate{background:transparent!important;color:#ffffff!important;border:1px solid rgba(255,255,255,.30)!important;}
      .l-box h3::before,.l-box h3:before,.section-title::before,.section-title:before,.comics-detail .section-title::before{background:#ffffff!important;background-color:#ffffff!important;}
      .comics-chapters__item.is-lastread,.comics-chapters__item.is-current,.comics-chapters__item.active{background:#ffffff!important;color:#111111!important;border-color:#ffffff!important;}
      .bzmh-p1-state-title{color:#ffffff!important;}
      .bzmh-p1-state-desc{color:#a1a1aa!important;}
      .bzmh-p1-state-btn{background:#ffffff!important;color:#111111!important;}
    }
    .koma-detail-cover{display:none;}
    @media (min-width: 580px){
      .index,.classify,.search,.l-content,.l-box,.classify .l-box,.search .l-content,.classify-items{max-width:none!important;width:100%!important;margin-left:0!important;margin-right:0!important;box-sizing:border-box!important;}
      .index,.classify,.search{padding-left:14px!important;padding-right:14px!important;box-sizing:border-box!important;}
      .index .l-content,.index .l-box,.classify .l-content,.classify .l-box,.classify .classify-items,.search .l-content,.search .l-box,.search .classify-items{padding-left:0!important;padding-right:0!important;}
      .pure-g{margin-left:-5px!important;margin-right:-5px!important;width:calc(100% + 10px)!important;display:flex!important;flex-wrap:wrap!important;}
      .comics-card,.pure-g > .comics-card,.classify-items .comics-card,.search .comics-card{width:25%!important;padding-left:5px!important;padding-right:5px!important;box-sizing:border-box!important;}
      .comics-detail{max-width:1180px!important;margin-left:auto!important;margin-right:auto!important;}
    }
    @media (min-width: 820px){
      .comics-card,.pure-g > .comics-card,.classify-items .comics-card,.search .comics-card{width:20%!important;}
    }
    @media (min-width: 1080px){
      .comics-card,.pure-g > .comics-card,.classify-items .comics-card,.search .comics-card{width:16.6667%!important;}
    }
    @media (min-width: 720px){
      .home-menu .pure-menu-heading{display:none!important;visibility:hidden!important;}
      .comics-detail,.comics-detail .header,.comics-detail .header .home-menu,.comics-detail .comic-layout,.comics-detail .loading-box{background:transparent!important;background-color:transparent!important;box-shadow:none!important;backdrop-filter:none!important;-webkit-backdrop-filter:none!important;}
      .comics-detail .header .home-menu .nav > .pure-menu-list:nth-child(2){visibility:hidden!important;opacity:0!important;pointer-events:none!important;}
      .comics-detail .loading-box{display:none!important;}
      .comics-detail .comic-layout{margin-top:0!important;padding-top:62px!important;}
      .comic-chapter .chapter-main{max-width:920px!important;margin-left:auto!important;margin-right:auto!important;}
      .comics-detail .de-info-wr{padding:8px 0 12px!important;min-height:0!important;background:transparent!important;border-radius:0!important;overflow:visible!important;}
      .comics-detail .de-info__bg,.comics-detail .de-info__overlay,.comics-detail .de-info__overlay .overlay-bottom{display:none!important;}
      .comics-detail .de-info-wr .l-content > div{margin:0 16px!important;max-width:none!important;}
      .comics-detail .de-info__box{margin-top:0!important;border-radius:14px!important;display:flex!important;flex-wrap:nowrap!important;align-items:flex-start!important;gap:24px!important;padding:22px!important;}
      .comics-detail .de-info__box > .pure-u-1-1{flex:1!important;min-width:0!important;width:auto!important;}
      .comics-detail .koma-detail-cover{display:block!important;flex:0 0 186px!important;width:186px!important;border-radius:10px!important;overflow:hidden!important;box-shadow:0 8px 24px rgba(0,0,0,.22)!important;background:rgba(128,128,128,.12)!important;}
      .comics-detail .koma-detail-cover img{display:block!important;width:100%!important;height:auto!important;object-fit:contain!important;}
    }
    """

    /// 直接写入 PageLoader 改写后的 HTML <head> 内，保证 WebKit 首帧渲染即完全是 Koma 样式
    static func prerenderStyleTag(isSearchPage: Bool) -> String {
        let extra = isSearchPage ? ("\n" + searchPageHideHeaderCSS) : ""
        return "<style id=\"bzmh-prerender-koma\">\(nativeTopChromeHideCSS)\(extra)\n\(monoThemeCSS)</style>"
    }

    /// 在 WKUserScript(.atDocumentStart) 执行的早期样式注入，覆盖站内点击跳转等直接加载场景
    static func earlyInjectionJS(hideTopChrome: Bool) -> String {
        let combined = hideTopChrome ? (nativeTopChromeHideCSS + "\n" + monoThemeCSS) : monoThemeCSS
        let escaped = combined
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "${", with: "\\${")
        let searchHideEscaped = searchPageHideHeaderCSS
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "`", with: "\\`")
            .replacingOccurrences(of: "${", with: "\\${")
        return """
        (function () {
          if (location.pathname.indexOf('/comic/chapter/') >= 0 || location.pathname.indexOf('/user/my_bookshelf') >= 0 || location.pathname.indexOf('/user/history') >= 0) return;
          var isSearch = location.pathname.indexOf('/search') >= 0;
          function mount() {
            if (document.getElementById('bzmh-3d-showcase')) return;
            if (document.getElementById('bzmh-prerender-koma') || document.getElementById('bzmh-mono-theme')) return;
            var root = document.head || document.documentElement;
            if (!root) return;
            var st = document.createElement('style');
            st.id = 'bzmh-mono-theme';
            st.textContent = `\(escaped)` + (isSearch ? `\n\(searchHideEscaped)` : '');
            root.appendChild(st);
          }
          mount();
          if (!document.getElementById('bzmh-mono-theme')) {
            document.addEventListener('DOMContentLoaded', mount, { once: true });
          }
          function mountDetailCover() {
            var box = document.querySelector('.comics-detail .de-info__box');
            if (!box || box.querySelector('.koma-detail-cover')) return;
            var src = '';
            var bg = document.querySelector('.comics-detail .de-info__bg');
            if (bg) {
              var m = (bg.style.backgroundImage || '').match(/url\\(["']?([^"')]+)["']?\\)/i);
              if (m && m[1]) src = m[1];
            }
            if (!src) {
              var meta = document.querySelector('meta[name="og:image"],meta[property="og:image"]');
              if (meta) src = meta.getAttribute('content') || '';
            }
            if (!src) return;
            var wrap = document.createElement('div');
            wrap.className = 'koma-detail-cover';
            var img = document.createElement('img');
            img.src = src;
            img.alt = '';
            wrap.appendChild(img);
            box.insertBefore(wrap, box.firstChild);
          }
          if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', mountDetailCover, { once: true });
          } else {
            mountDetailCover();
          }
          setTimeout(mountDetailCover, 250);
        })();
        """
    }
}
