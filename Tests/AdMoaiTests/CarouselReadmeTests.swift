import AdMoai
import Foundation
import Testing
#if canImport(SwiftUI) && canImport(UIKit)
    import SwiftUI
#endif
#if canImport(UIKit)
    import UIKit
#endif

// Feature: Every example of the README's "Carousel" section compiles
//   As a publisher's developer copying a Carousel example from the README
//   I want it to compile against the shipped SDK
//   So that a README edit that nobody compiled never reaches me
//
// Scenario: The Swift listings of README "## Carousel" (all its subsections, in order) are the code
//   between the `CAROUSEL-README-BEGIN` / `CAROUSEL-README-END` marker pairs below, minus the
//   `#if` / `#endif` lines that keep the UIKit and SwiftUI listings to the platforms that have
//   them (they compile in the iOS simulator job). `ReadmeListingTests` compares the two, so they
//   cannot drift.

// CAROUSEL-README-BEGIN
// swiftformat:disable all

/// A slide's text content, or nil when the key is absent: hide that element.
func text(_ key: String, of slide: Slide) -> String? {
    slide.contents.getContent(key: key)?.value.description
}

/// The Carousel's shared content, shown once for the whole Carousel.
func sharedText(_ key: String, of creative: Creative) -> String? {
    creative.contents.getContent(key: key)?.value.description
}

func isCarousel(_ creative: Creative) -> Bool {
    creative.metadata?.effectiveStandardFormatKey == "carousel" && !creative.slides.isEmpty
}

// swiftformat:enable all
// CAROUSEL-README-END

#if canImport(UIKit)
    // CAROUSEL-README-BEGIN
    // swiftformat:disable all

    /// A Carousel only the rider moves: drag, arrows, dots. No timer.
    final class ManualCarouselView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
        private let sdk: AdMoai
        private let creative: Creative
        private let pager: UICollectionView
        private let dots = UIPageControl()
        private var current = 0                 // the slide on screen now
        private var shown = false

        init(sdk: AdMoai, creative: Creative) {
            self.sdk = sdk
            self.creative = creative
            let layout = UICollectionViewFlowLayout()
            layout.scrollDirection = .horizontal
            layout.minimumLineSpacing = 0
            pager = UICollectionView(frame: .zero, collectionViewLayout: layout)
            super.init(frame: .zero)
            pager.isPagingEnabled = true
            pager.showsHorizontalScrollIndicator = false
            pager.dataSource = self
            pager.delegate = self
            pager.register(SlideCell.self, forCellWithReuseIdentifier: SlideCell.id)
            dots.numberOfPages = creative.slides.count
            dots.addTarget(self, action: #selector(dotTapped), for: .valueChanged)
            addSubview(pager)
            addSubview(dots)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            pager.frame = bounds
            dots.frame = CGRect(x: 0, y: bounds.height - 28, width: bounds.width, height: 28)
        }

        // First show: call this when your visibility rule passes for the Carousel
        // (50% of it on screen for one continuous second). A view, not a move.
        func carouselBecameVisible() {
            guard !shown else { return }
            shown = true
            sdk.fireImpression(tracking: creative.tracking)
            sdk.trackSlideView(creative.slides[current])
        }

        // The rider dragged and the pager came to rest on a page.
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            settle(by: .user)
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate { settle(by: .user) }  // released without a fling: no deceleration follows
        }

        // Arrows and dots: the rider asked for a page. The scroll ends in
        // scrollViewDidEndScrollingAnimation, which reports it.
        @objc func nextTapped() { scroll(to: current + 1) }
        @objc func previousTapped() { scroll(to: current - 1) }
        @objc private func dotTapped() { scroll(to: dots.currentPage) }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            settle(by: .user)
        }

        private func scroll(to index: Int) {
            guard creative.slides.indices.contains(index) else { return }
            pager.scrollToItem(at: IndexPath(item: index, section: 0), at: .centeredHorizontally, animated: true)
        }

        /// The one place a move is reported: once, after the page settled.
        private func settle(by change: SlideChange) {
            let width = max(pager.bounds.width, 1)
            let index = Int((pager.contentOffset.x / width).rounded())
            guard index != current, creative.slides.indices.contains(index) else { return }
            current = index
            dots.currentPage = index
            sdk.trackSlideChange(to: creative.slides[index], by: change)
        }

        // A tap on a slide: open its destination, then record the click.
        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            let slide = creative.slides[indexPath.item]
            guard let link = text("destination_url", of: slide), let url = URL(string: link) else { return }
            UIApplication.shared.open(url) { [sdk, creative] opened in
                if opened { sdk.trackSlideClick(slide, in: creative) }       // never fireClick
            }
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            creative.slides.count
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: SlideCell.id, for: indexPath)
            (cell as? SlideCell)?.show(creative.slides[indexPath.item])
            return cell
        }

        func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                            sizeForItemAt indexPath: IndexPath) -> CGSize {
            collectionView.bounds.size
        }
    }

    /// One page. Load `image` with your image loader; hide an element whose key is absent.
    final class SlideCell: UICollectionViewCell {
        static let id = "slide"
        private let headline = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            contentView.addSubview(headline)
        }

        required init?(coder: NSCoder) { nil }

        func show(_ slide: Slide) {
            headline.text = text("headline", of: slide)
            headline.isHidden = headline.text == nil
            headline.frame = contentView.bounds.insetBy(dx: 16, dy: 16)
        }
    }

    // swiftformat:enable all
    // CAROUSEL-README-END

    // CAROUSEL-README-BEGIN
    // swiftformat:disable all

    /// A Carousel that plays by itself every few seconds, and that the rider can still move.
    final class AutoPlayCarouselView: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
        private let sdk: AdMoai
        private let creative: Creative
        private let pager: UICollectionView
        private let interval: TimeInterval
        private var timer: Timer?
        private var current = 0
        private var shown = false
        private var visible = false
        /// Who started the scroll that is running now. A pager cannot tell you, so you remember it.
        private var movedBy: SlideChange = .user

        init(sdk: AdMoai, creative: Creative, interval: TimeInterval = 4) {
            self.sdk = sdk
            self.creative = creative
            self.interval = interval
            let layout = UICollectionViewFlowLayout()
            layout.scrollDirection = .horizontal
            layout.minimumLineSpacing = 0
            pager = UICollectionView(frame: .zero, collectionViewLayout: layout)
            super.init(frame: .zero)
            pager.isPagingEnabled = true
            pager.dataSource = self
            pager.delegate = self
            pager.register(SlideCell.self, forCellWithReuseIdentifier: SlideCell.id)
            addSubview(pager)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            pager.frame = bounds
        }

        // Every time your visibility rule passes. The first time is the first show: a view, not
        // a move. Auto-play starts, or resumes, whenever the Carousel is visible.
        func carouselBecameVisible() {
            visible = true
            if !shown {
                shown = true
                sdk.fireImpression(tracking: creative.tracking)
                sdk.trackSlideView(creative.slides[current])
            }
            startTimer()
        }

        // Off screen: stop the timer, so nothing moves (and nothing is reported) unseen.
        func carouselBecameHidden() {
            visible = false
            stopTimer()
        }

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            if newWindow == nil { carouselBecameHidden() }
        }

        // The timer advances: mark the move automatic BEFORE starting the scroll.
        // After the last slide it loops back to the first.
        private func advance() {
            guard creative.slides.count > 1 else { return }
            movedBy = .automatic
            let next = (current + 1) % creative.slides.count
            pager.scrollToItem(at: IndexPath(item: next, section: 0), at: .centeredHorizontally, animated: true)
        }

        func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
            settle(by: movedBy)
        }

        // The rider grabs the Carousel during auto-play: that move is the rider's.
        // Pause while the finger is down, and restart the countdown when the page settles.
        func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
            movedBy = .user
            stopTimer()
        }

        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
            settle(by: .user)
            startTimer()
        }

        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
            if !decelerate {                     // released without a fling: no deceleration follows
                settle(by: .user)
                startTimer()
            }
        }

        private func settle(by change: SlideChange) {
            movedBy = .user                      // anything not started by the timer is the rider's
            let width = max(pager.bounds.width, 1)
            let index = Int((pager.contentOffset.x / width).rounded())
            guard index != current, creative.slides.indices.contains(index) else { return }
            current = index
            sdk.trackSlideChange(to: creative.slides[index], by: change)
        }

        private func startTimer() {
            stopTimer()
            guard visible else { return }        // a drag that ends off screen does not restart it
            timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
                self?.advance()
            }
        }

        private func stopTimer() {
            timer?.invalidate()
            timer = nil
        }

        func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
            let slide = creative.slides[indexPath.item]
            guard let link = text("destination_url", of: slide), let url = URL(string: link) else { return }
            stopTimer()                          // the rider is leaving for the destination
            UIApplication.shared.open(url) { [sdk, creative] opened in
                if opened { sdk.trackSlideClick(slide, in: creative) }
            }
        }

        func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
            creative.slides.count
        }

        func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: SlideCell.id, for: indexPath)
            (cell as? SlideCell)?.show(creative.slides[indexPath.item])
            return cell
        }

        func collectionView(_ collectionView: UICollectionView, layout: UICollectionViewLayout,
                            sizeForItemAt indexPath: IndexPath) -> CGSize {
            collectionView.bounds.size
        }
    }

    // swiftformat:enable all
    // CAROUSEL-README-END
#endif

#if canImport(SwiftUI) && canImport(UIKit)
    // CAROUSEL-README-BEGIN
    // swiftformat:disable all

    /// SwiftUI, manual and automatic in one view: pass `autoPlay` to let it advance by itself.
    @available(iOS 17.0, *)
    struct CarouselView: View {
        let sdk: AdMoai
        let creative: Creative
        var autoPlay: Duration? = nil                    // e.g. .seconds(4); nil = manual only

        @State private var selection = 0
        @State private var shown = false
        /// Who caused the next change of `selection`. Anything else (a drag, a dot,
        /// an arrow) is the rider's.
        @State private var nextChangeBy: SlideChange = .user
        @Environment(\.openURL) private var openURL

        var body: some View {
            VStack {
                TabView(selection: $selection) {
                    ForEach(Array(creative.slides.enumerated()), id: \.element.slideId) { index, slide in
                        SlidePage(slide: slide)
                            .tag(index)
                            .onTapGesture { open(slide) }
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))   // the dots move it too: the rider's
                .onChange(of: selection) { _, index in
                    sdk.trackSlideChange(to: creative.slides[index], by: nextChangeBy)
                    nextChangeBy = .user
                }
                HStack {
                    Button("Previous") { selection = max(selection - 1, 0) }
                    Spacer()
                    Button("Next") { selection = min(selection + 1, creative.slides.count - 1) }
                }
            }
            .onAppear {                                   // or your own visibility rule
                guard !shown else { return }
                shown = true
                sdk.fireImpression(tracking: creative.tracking)
                sdk.trackSlideView(creative.slides[selection])
            }
            // Auto-play. The countdown restarts after every change, the rider's included,
            // and stops when the view goes away.
            .task(id: selection) {
                guard let autoPlay, creative.slides.count > 1 else { return }
                try? await Task.sleep(for: autoPlay)
                guard !Task.isCancelled else { return }
                nextChangeBy = .automatic                 // mark it BEFORE moving
                withAnimation { selection = (selection + 1) % creative.slides.count }
            }
        }

        private func open(_ slide: Slide) {
            guard let link = text("destination_url", of: slide), let url = URL(string: link) else { return }
            openURL(url, completion: { opened in
                if opened { sdk.trackSlideClick(slide, in: creative) }
            })
        }
    }

    @available(iOS 17.0, *)
    struct SlidePage: View {
        let slide: Slide

        var body: some View {
            VStack {
                if let image = text("image", of: slide) {
                    AsyncImage(url: URL(string: image)) { $0.resizable().scaledToFill() } placeholder: { Color.gray }
                }
                if let headline = text("headline", of: slide) { Text(headline).font(.headline) }
            }
        }
    }

    // swiftformat:enable all
    // CAROUSEL-README-END
#endif

// The listings compile; this proves the helpers above them read what a served Carousel carries.
struct CarouselReadmeTests {
    @Test func theHelpersReadTheSlideAndTheSharedContent() throws {
        let json = """
        {
          "contents": [
            { "key": "brand_logo", "type": "image", "value": "https://cdn/logo.png" },
            { "key": "slides", "type": "slides", "value": [
              {"slideId": "slide_1", "position": 1, "contents": [
                {"key": "image", "type": "image", "value": "https://cdn/1.png"},
                {"key": "destination_url", "type": "url", "value": "https://acme/1"}]}
            ] }
          ],
          "advertiser": { "name": "Acme" },
          "tracking": {},
          "metadata": { "effectiveStandardFormatKey": "carousel" }
        }
        """
        let creative = try JSONDecoder().decode(Creative.self, from: Data(json.utf8))
        #expect(isCarousel(creative))
        #expect(sharedText("brand_logo", of: creative) == "https://cdn/logo.png")
        #expect(text("image", of: creative.slides[0]) == "https://cdn/1.png")
        #expect(text("headline", of: creative.slides[0]) == nil)
    }
}
