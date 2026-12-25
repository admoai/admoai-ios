# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.14.0](https://github.com/admoai/admoai-ios/compare/v1.13.1...v1.14.0) (2026-12-25)


### Added

* **save-to-wallet-ads:** an app declares that it shows Save to Wallet ads ([#158](https://github.com/admoai/admoai-ios/issues/158)) ([6d70602](https://github.com/admoai/admoai-ios/commit/6d706026546429cac09d84e5d2a7992ac9ac0ab5))

## [1.13.1](https://github.com/admoai/admoai-ios/compare/v1.13.0...v1.13.1) (2026-12-17)


### Fixed

* **forms:** an opened survey reopens with a new controller after the serve's deadline ([#153](https://github.com/admoai/admoai-ios/issues/153)) ([9f3cf52](https://github.com/admoai/admoai-ios/commit/9f3cf526f8685cfc3620f920f0886700d1fa101d))


### Documentation

* **readme:** journey surveys, and journey form screens route on formExperience ([#151](https://github.com/admoai/admoai-ios/issues/151)) ([0760dcc](https://github.com/admoai/admoai-ios/commit/0760dcc2323bc6270a167891ef82b2699e72b38f))

## [1.13.0](https://github.com/admoai/admoai-ios/compare/v1.12.0...v1.13.0) (2026-12-12)


### Added

* a general form entry point opens surveys through the existing controller ([#134](https://github.com/admoai/admoai-ios/issues/134)) ([b3fabc4](https://github.com/admoai/admoai-ios/commit/b3fabc418c9cc1f84e14502762817007bcdeb10f))
* an app declares surveys and reads the survey descriptor ([#132](https://github.com/admoai/admoai-ios/issues/132)) ([f64d8b2](https://github.com/admoai/admoai-ios/commit/f64d8b2bcd0763d636b95604b615c035a6959360))
* survey step events fire once per step, and an untapped survey expires by itself ([#136](https://github.com/admoai/admoai-ios/issues/136)) ([c0d1c48](https://github.com/admoai/admoai-ios/commit/c0d1c48db6982a4e3a66f5bb03d2f85e49bb72e4))
* trackSlideChange reports a Carousel move as the user's or automatic ([1ac5b0d](https://github.com/admoai/admoai-ios/commit/1ac5b0dfb44b15fa1d8f876a4e917e9dea17a469))


### Documentation

* **readme:** surveys how-to with compiled examples, and the 1.12.0 listing compiles unchanged ([#138](https://github.com/admoai/admoai-ios/issues/138)) ([2788ea6](https://github.com/admoai/admoai-ios/commit/2788ea6d6f0637c7d5bc33fa64beb719aeff5f22))

## [1.12.0](https://github.com/admoai/admoai-ios/compare/v1.11.0...v1.12.0) (2026-12-07)


### Added

* time each decision request and add the timing values to its first-party tracking events ([#125](https://github.com/admoai/admoai-ios/issues/125)) ([f3f8e71](https://github.com/admoai/admoai-ios/commit/f3f8e7190adabe573608d562896616c5c8341c39))


### Documentation

* **readme:** the engine reads the non-binary gender spellings as other ([#129](https://github.com/admoai/admoai-ios/issues/129)) ([4e7a067](https://github.com/admoai/admoai-ios/commit/4e7a067aa7c66e994b2fbb4ad560baf615f3ce11))

## [1.11.0](https://github.com/admoai/admoai-ios/compare/v1.10.0...v1.11.0) (2026-12-03)


### Added

* document lead generation forms and make the interactive experience API public ([#114](https://github.com/admoai/admoai-ios/issues/114)) ([2c76e17](https://github.com/admoai/admoai-ios/commit/2c76e175e0398cfbb68c7e0848580f008bedf1c8))
* interactive experience opt-in, keys-only availability and descriptor decode ([#106](https://github.com/admoai/admoai-ios/issues/106)) ([6cf4a31](https://github.com/admoai/admoai-ios/commit/6cf4a311cdf2ce76a50d50309f9c4d6817640e47))
* lead form bridge protocol held to the interactive experience contract ([#109](https://github.com/admoai/admoai-ios/issues/109)) ([6c5957a](https://github.com/admoai/admoai-ios/commit/6c5957afbe7ab74dc64574b774bf05860e039f50))
* lead form controller, secure web view and UIKit containers ([#110](https://github.com/admoai/admoai-ios/issues/110)) ([4332fbc](https://github.com/admoai/admoai-ios/commit/4332fbc15451aaf4270a43b71d5daac55bdb01cb))
* lead form prefill values, form events, links and disposal ([#112](https://github.com/admoai/admoai-ios/issues/112)) ([0c4b270](https://github.com/admoai/admoai-ios/commit/0c4b2704ad52273a4867dcbfcf42c1172d0cd201))


### Fixed

* lead form handshake deadlines, lost tap, website click and parity ([#119](https://github.com/admoai/admoai-ios/issues/119)) ([80c2e1c](https://github.com/admoai/admoai-ios/commit/80c2e1c6a4e411a4a9e57094cd89952eefff3ddc))


### Documentation

* guide every standard format and templates based on a standard ([#103](https://github.com/admoai/admoai-ios/issues/103)) ([327ff6b](https://github.com/admoai/admoai-ios/commit/327ff6bc697db20facc2bb875b0f2a62603ecac8))
* lead generation forms as a full implementation guide ([#121](https://github.com/admoai/admoai-ios/issues/121)) ([d5b3d87](https://github.com/admoai/admoai-ios/commit/d5b3d874a0d651a0d8b0bdd8c0f67fc72be055f7))
* step 1 says the opt-in decides whether a lead generation ad is served, the key list only decides prefill ([#123](https://github.com/admoai/admoai-ios/issues/123)) ([73915c3](https://github.com/admoai/admoai-ios/commit/73915c3d097c931cd3a83d1edd0b4fa61fe1d3e4))

## [1.10.0](https://github.com/admoai/admoai-ios/compare/v1.9.0...v1.10.0) (2026-11-19)


### Added

* device category collection ([#89](https://github.com/admoai/admoai-ios/issues/89)) ([ae6b630](https://github.com/admoai/admoai-ios/commit/ae6b630dcce3f539259c440bdf89f90e77886dc5))
* rename the trip audience presets to activity presets ([#96](https://github.com/admoai/admoai-ios/issues/96)) ([3688100](https://github.com/admoai/admoai-ios/commit/3688100fec7f1fe531270e2e2271809aa6ee544c)), closes [#95](https://github.com/admoai/admoai-ios/issues/95)
* scenarios runner accepts the device request key ([#92](https://github.com/admoai/admoai-ios/issues/92)) ([102faff](https://github.com/admoai/admoai-ios/commit/102faffe5411bd80296f5469020af5a3bf181146))
* typed audience targeting helpers and device model ([#88](https://github.com/admoai/admoai-ios/issues/88)) ([406f77a](https://github.com/admoai/admoai-ios/commit/406f77a9f3a579285a91fe617120121ccddcb01d))


### Fixed

* surface the engine's error code on every 4xx and document audience value meanings ([#98](https://github.com/admoai/admoai-ios/issues/98)) ([27cb6aa](https://github.com/admoai/admoai-ios/commit/27cb6aa226045791c0f003858271749531fb6629))


### Documentation

* **readme:** state the tolerant reader guarantees next to the response model ([#83](https://github.com/admoai/admoai-ios/issues/83)) ([83beca8](https://github.com/admoai/admoai-ios/commit/83beca841a3a8deef78f4f6032a844be4931e0f4))

## [1.9.0](https://github.com/admoai/admoai-ios/compare/v1.8.0...v1.9.0) (2026-11-09)


### Added

* expose standard format metadata and carousel slides ([#72](https://github.com/admoai/admoai-ios/issues/72)) ([d489231](https://github.com/admoai/admoai-ios/commit/d489231d591ebc77600aac4d75a1eb2db5967cae))
* expose the creative's asset context and run the live standard-format and Carousel scenarios ([#78](https://github.com/admoai/admoai-ios/issues/78)) ([37b576d](https://github.com/admoai/admoai-ios/commit/37b576d0c332c1b49790431ab5dc6403d786d731))
* slide view and click helpers with per-response dedup ([#73](https://github.com/admoai/admoai-ios/issues/73)) ([e4ac52f](https://github.com/admoai/admoai-ios/commit/e4ac52fa25fa61dd13dde7d7397238f1b85b7bd2))


### Fixed

* a slide tap sends only its default click, and a view only its slide_view ([#79](https://github.com/admoai/admoai-ios/issues/79)) ([2416f54](https://github.com/admoai/admoai-ios/commit/2416f54d2af747452b15a46c34416d9156c7e8cd))

## [1.8.0](https://github.com/admoai/admoai-ios/compare/v1.7.1...v1.8.0) (2026-10-22)


### Added

* the journey-e2e runner builds and runs on Linux ([#57](https://github.com/admoai/admoai-ios/issues/57)) ([f4c6f3a](https://github.com/admoai/admoai-ios/commit/f4c6f3a9aa7905b9b3be50fb9dcc6acb95eee75c))


### Fixed

* **e2e:** the Linux harness never calls the URL client after stopLoading ([#66](https://github.com/admoai/admoai-ios/issues/66)) ([21fbea6](https://github.com/admoai/admoai-ios/commit/21fbea6796765e8b79ef71d790a94617b7e63c3b))


### Changed

* remove the Demo app; it is archived under the tag sample-app-archive ([#63](https://github.com/admoai/admoai-ios/issues/63)) ([4136c07](https://github.com/admoai/admoai-ios/commit/4136c07ef76be00adaf84b0774c1a187f7867049))
* review each PR once with CodeRabbit, not on every push ([#71](https://github.com/admoai/admoai-ios/issues/71)) ([77ff076](https://github.com/admoai/admoai-ios/commit/77ff076e3c9aceb7f45cc3dffbcc484100ff842a))
* review on demand with CodeRabbit, and skip the automation bot's PRs ([#70](https://github.com/admoai/admoai-ios/issues/70)) ([552f897](https://github.com/admoai/admoai-ios/commit/552f8975ccb8d006470815e1b2660c425eb3d747))

## [1.7.1](https://github.com/admoai/admoai-ios/compare/v1.7.0...v1.7.1) (2026-10-20)


### Fixed

* a re-rendered pin no longer re-sends its view beacon; reported pin_view counts are unchanged ([#49](https://github.com/admoai/admoai-ios/issues/49)) ([6b538f4](https://github.com/admoai/admoai-ios/commit/6b538f4d195878152b65f971cbd14ffa8a6e3156))

## [1.7.0](https://github.com/admoai/admoai-ios/compare/v1.6.1...v1.7.0) (2026-10-13)


### Added

* sponsored pin distance search, matched points and point-level tracking ([#44](https://github.com/admoai/admoai-ios/issues/44)) ([dc9e34a](https://github.com/admoai/admoai-ios/commit/dc9e34a875fbedba0083baa31b42e9f3cd123121))


### Fixed

* the click beacon no longer follows the tracking redirect ([#47](https://github.com/admoai/admoai-ios/issues/47)) ([eb8c651](https://github.com/admoai/admoai-ios/commit/eb8c6511a4f866ebacd2dd9dc342bed8f94af1b6)), closes [#37](https://github.com/admoai/admoai-ios/issues/37)


### Documentation

* say that a Sponsored Pin campaign needs a distance search to serve ([#45](https://github.com/admoai/admoai-ios/issues/45)) ([08123b1](https://github.com/admoai/admoai-ios/commit/08123b187dabebb3164054017b8841e393e7c0cb))

## [1.6.1](https://github.com/admoai/admoai-ios/compare/v1.6.0...v1.6.1) (2026-09-22)


### Fixed

* reject tracker URLs with embedded credentials or fragments ([#42](https://github.com/admoai/admoai-ios/issues/42)) ([7f119de](https://github.com/admoai/admoai-ios/commit/7f119de07541340073eade561cc32e1c02913f61))

## [1.6.0](https://github.com/admoai/admoai-ios/compare/v1.5.0...v1.6.0) (2026-09-21)


### Added

* fan out third-party event trackers from fireImpression and fireClick ([#41](https://github.com/admoai/admoai-ios/issues/41)) ([205083d](https://github.com/admoai/admoai-ios/commit/205083d5568787274f91e6e7193e19ff6d3675bf))


### Documentation

* **sdk:** make the Journey Ads guide a self-service publisher contract ([#35](https://github.com/admoai/admoai-ios/issues/35)) ([02b676e](https://github.com/admoai/admoai-ios/commit/02b676ea076b534ef227c509225ef211ba0e4318))

## [1.5.0](https://github.com/admoai/admoai-ios/compare/v1.4.0...v1.5.0) (2026-08-04)


### Added

* add Journey Takeover Ads support (v1.5.0) ([#28](https://github.com/admoai/admoai-ios/issues/28)) ([aca0583](https://github.com/admoai/admoai-ios/commit/aca0583f286bf6cc19f1b30fde8ae9700114a6fc))


### Fixed

* **release:** stop duplicating the repo path in generated CHANGELOG links ([#33](https://github.com/admoai/admoai-ios/issues/33)) ([b7a2eed](https://github.com/admoai/admoai-ios/commit/b7a2eedf2159d79460ae7360e6b63fa46a8b400b))
* **sdk:** wave 3 — P2 cross-SDK parity sweep ([#31](https://github.com/admoai/admoai-ios/issues/31)) ([e4c42d4](https://github.com/admoai/admoai-ios/commit/e4c42d4e240900205d98c49de4c264c2646803a6))


### Documentation

* consolidate duplicate v1.4.0 CHANGELOG entries ([#23](https://github.com/admoai/admoai-ios/issues/23)) ([21495ad](https://github.com/admoai/admoai-ios/commit/21495ad1fe2c752dcc8ef8f644a06f0ab5f02aa2))

## [1.4.0](https://github.com/admoai/admoai-ios/compare/v1.3.0...v1.4.0) (2026-05-27)

### Added

* `Priority` enum (`house`, `sponsorship`, `standard`, `unknown`) — `Metadata.priority` is now strongly typed ([#21](https://github.com/admoai/admoai-ios/pull/21))
* `Accept-Language` and `X-Decision-Version` headers on tracking requests, matching decision request behavior ([#19](https://github.com/admoai/admoai-ios/pull/19))
* `minConfidence` range validation `[0.0, 1.0]` in `addDestinationTargeting` and `setDestinationTargeting` ([#20](https://github.com/admoai/admoai-ios/pull/20))
* `Version.swift` hardcoded `SDK_VERSION` constant — fixes `User-Agent: AdMoaiSDK/Unknown` in Swift Package Manager contexts ([#17](https://github.com/admoai/admoai-ios/pull/17))

### Fixed

* `AdMoai.init(config:userConfig:)` — the `userConfig` parameter was silently ignored and always overwritten with `.clear()` ([#18](https://github.com/admoai/admoai-ios/pull/18))

### Breaking Changes

* `Metadata.priority` type changed from `String` to `Priority`. Consumers reading this field must switch to enum cases or use `.rawValue` to retrieve the underlying string.

## [1.3.0](https://github.com/admoai/admoai-ios/admoai/admoai-ios/compare/v1.2.0...v1.3.0) (2026-01-08)


### Added

* add destination targeting sdk and sample app function ([#9](https://github.com/admoai/admoai-ios/admoai/admoai-ios/issues/9)) ([e49dc76](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/e49dc769d31cbb1d694f53db0723ba59bf5eef3c))

## [1.2.0](https://github.com/admoai/admoai-ios/admoai/admoai-ios/compare/v1.1.1...v1.2.0) (2025-12-12)


### Added

* add clear methods to DecisionRequestBuilder ([d16b83d](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/d16b83d99727ac859e3fb854b67bf22f9d3fcdad))
* add default parameter to fireClick method in AdMoai struct ([4ef9972](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/4ef99728a300cb29f3374ec54379daa04ce94019))
* enhance DeviceDetails to support macOS and improve optional handling for device information ([4c96ca5](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/4c96ca564f17d90f268f53993f728eb78599bd36))
* enhance targeting pickers with improved UI and functionality ([645777e](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/645777eaed79dfe537ef17652113d0b40d055e2d))
* expand DecisionRequestTests with comprehensive location and custom targeting scenarios ([aafb1eb](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/aafb1eba0c21235b94e6264cb7cee8b9426d9248))
* init ([2005d2c](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/2005d2c8af826d8070a58de65762605c849b8fdc))
* initial release of AdMoai iOS SDK with comprehensive features and documentation ([#1](https://github.com/admoai/admoai-ios/admoai/admoai-ios/issues/1)) ([edc59da](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/edc59da0b0c5c1e1d33e739119d7eca091f24e47))
* simplify Targeting struct and enhance DecisionRequestBuilder for unique location and custom targeting ([9bd0595](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/9bd05951ccd6dada097c52594f543181eb400f50))
* update AdMoaiTests to use secure base URL and add default config tests ([ac58f77](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/ac58f7783b752c12633fe9a3a753be5e4239c801))


### Fixed

* update base URL in DecisionRequestTests to use mock endpoint ([3bbfc48](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/3bbfc48eab85ba534fc4b7d72cca0340fddcbfc1))


### Changed

* change access level of value property in AnyCodable struct ([0cc9fc3](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/0cc9fc3aae99ce92708c67f89f0e837ccc0e5791))
* make sdk property public in ContentViewModel and update tracking logic in TrackingItemView ([695fd76](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/695fd768f1cec0054690ecaf5326abb62ee718d7))
* release 1.1.0 ([#2](https://github.com/admoai/admoai-ios/admoai/admoai-ios/issues/2)) ([663d76f](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/663d76fa82282cb73b82a0a79375f99832922800))
* rename files ([f195f8c](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/f195f8c6c6cd03a3b19c128681d7abaf8fe24aa8))
* update AppDetails struct to make name, version, buildNumber, and identifier optional ([bc83d9d](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/bc83d9de9d5fc990566ec1e687a7771bd374036c))
* update HTTPRequestView to use correct path and headers for API request preview ([29b4f10](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/29b4f10131bda5e65d78c8e205dc8d1a8562aeea))
* update method signature for addCustomTargeting in DecisionRequestBuilder ([bb1493f](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/bb1493f968955b6c08a079bebfbe7428f09d99e7))
* update tests ([93e1757](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/93e1757ebce9b7f8789784aa430c5c53e10c3672))


### Documentation

* generate SDK documentation for GitHub Pages ([d3d81ea](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/d3d81ea6ce6f47a36150b8164077a23e67106687))
* update docs ([1a80d68](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/1a80d68882d301522e92c39b57928ce0fb2e8b13))
* update README.md to include custom targeting example and logout cleanup instructions ([584ef84](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/584ef84afd659fe9b8b19af59514e27b8d64f241))

## [1.1.0](https://github.com/admoai/admoai-ios/admoai/admoai-ios/compare/0.1.0...v1.1.0) (2025-12-11)


### Added

* add clear methods to DecisionRequestBuilder ([d16b83d](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/d16b83d99727ac859e3fb854b67bf22f9d3fcdad))
* add default parameter to fireClick method in AdMoai struct ([4ef9972](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/4ef99728a300cb29f3374ec54379daa04ce94019))
* enhance DeviceDetails to support macOS and improve optional handling for device information ([4c96ca5](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/4c96ca564f17d90f268f53993f728eb78599bd36))
* enhance targeting pickers with improved UI and functionality ([645777e](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/645777eaed79dfe537ef17652113d0b40d055e2d))
* expand DecisionRequestTests with comprehensive location and custom targeting scenarios ([aafb1eb](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/aafb1eba0c21235b94e6264cb7cee8b9426d9248))
* initial release of AdMoai iOS SDK with comprehensive features and documentation ([#1](https://github.com/admoai/admoai-ios/admoai/admoai-ios/issues/1)) ([edc59da](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/edc59da0b0c5c1e1d33e739119d7eca091f24e47))
* simplify Targeting struct and enhance DecisionRequestBuilder for unique location and custom targeting ([9bd0595](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/9bd05951ccd6dada097c52594f543181eb400f50))
* update AdMoaiTests to use secure base URL and add default config tests ([ac58f77](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/ac58f7783b752c12633fe9a3a753be5e4239c801))


### Fixed

* update base URL in DecisionRequestTests to use mock endpoint ([3bbfc48](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/3bbfc48eab85ba534fc4b7d72cca0340fddcbfc1))


### Changed

* change access level of value property in AnyCodable struct ([0cc9fc3](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/0cc9fc3aae99ce92708c67f89f0e837ccc0e5791))
* make sdk property public in ContentViewModel and update tracking logic in TrackingItemView ([695fd76](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/695fd768f1cec0054690ecaf5326abb62ee718d7))
* rename files ([f195f8c](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/f195f8c6c6cd03a3b19c128681d7abaf8fe24aa8))
* update AppDetails struct to make name, version, buildNumber, and identifier optional ([bc83d9d](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/bc83d9de9d5fc990566ec1e687a7771bd374036c))
* update HTTPRequestView to use correct path and headers for API request preview ([29b4f10](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/29b4f10131bda5e65d78c8e205dc8d1a8562aeea))
* update method signature for addCustomTargeting in DecisionRequestBuilder ([bb1493f](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/bb1493f968955b6c08a079bebfbe7428f09d99e7))


### Documentation

* generate SDK documentation for GitHub Pages ([d3d81ea](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/d3d81ea6ce6f47a36150b8164077a23e67106687))
* update docs ([1a80d68](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/1a80d68882d301522e92c39b57928ce0fb2e8b13))
* update README.md to include custom targeting example and logout cleanup instructions ([584ef84](https://github.com/admoai/admoai-ios/admoai/admoai-ios/commit/584ef84afd659fe9b8b19af59514e27b8d64f241))

## [0.1.0] - 2024-11-01

### Added
- Initial release of AdMoai iOS SDK
- Ad request and decision API with `DecisionRequestBuilder`
- Support for targeting (location, demographics, interests, custom attributes)
- Real-time ad tracking (impressions, clicks, custom events)
- Swift Package Manager support
- Configuration management (user, app, and SDK configs)
- Error handling with structured exception types
- SwiftUI and UIKit compatibility
- Demo application demonstrating SDK integration
- Comprehensive documentation with DocC

### Technical Details
- **Minimum iOS**: 14.0
- **Minimum macOS**: 11.0
- **Swift Version**: 5.9+
- **Supported Platforms**: iOS, macOS
- **Package Manager**: Swift Package Manager
- **Architecture**: Modern Swift with async/await support

[0.1.0]: https://github.com/admoai/admoai-ios/releases/tag/v0.1.0
