Feature: An app declares that it shows Save to Wallet ads
  As a publisher's tech team
  I want these ads only after I declare, in one line, that my app shows them
  So that upgrading the SDK never changes what my viewers are shown, and no viewer is given an ad my app cannot open

  A Save to Wallet ad is an ordinary creative: the app opens its link in the system browser and fires
  the ad's one click. The SDK has no wallet code and sends nothing about the pass. The request property
  is interactiveExperience.supportedTypes. These ads are served only on API version "2025-11-01".

  Scenario: Upgrading alone declares nothing
    Given the app declared nothing
    When the app builds a decision request
    Then the request has no interactiveExperience extension
    And Save to Wallet is reported as not enabled

  Scenario: An app that declared only Save to Wallet lists it alone and holds no values
    Given the app declared Save to Wallet
    When the app builds a decision request
    Then the request is supported, with no attribute keys, and lists save_to_wallet only

  Scenario: A platform without a secure form view still declares Save to Wallet
    Given the app declared lead forms, surveys and Save to Wallet on a platform without a secure form view
    When the app builds a decision request
    Then the request lists save_to_wallet only

  Scenario: An app that also shows lead forms keeps receiving them
    Given the app opted in to lead forms with a provider holding email
    And the app declared Save to Wallet
    When the app builds a decision request
    Then the request carries email and lists lead_generation, then save_to_wallet

  Scenario: An app that declared everything lists everything
    Given the app declared lead forms, surveys and Save to Wallet
    When the app builds a decision request
    Then the request lists lead_generation, preference_collector, then save_to_wallet

  Scenario: Withdrawing the declaration returns to the lead-form request
    Given the app opted in to lead forms with a provider holding email
    And the app declared Save to Wallet and then withdrew it
    When the app builds a decision request
    Then the request has no supportedTypes

  Scenario: The tap's link reaches the app whole
    Given a decision with a Save to Wallet creative whose link has a part after "#"
    When the app reads the creative
    Then the link is the one the engine sent, including that part
    And the creative carries no form
