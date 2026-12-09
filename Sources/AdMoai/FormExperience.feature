Feature: An app declares surveys explicitly, and survey descriptors are decoded without changing the existing API
  As a publisher's tech team
  I want my app to receive surveys only after I declare, in one line, that it shows them
  So that upgrading the SDK never changes what my viewers are shown, my existing code keeps compiling, and an unusable form never breaks my ad response

  Surveys are the Preference Collector experience type. The request property is
  interactiveExperience.supportedTypes; absent means lead forms only. The closed
  InteractiveExperience enum gains no case: through it a survey reads as unsupported. Surveys are
  served only on API version "2025-11-01". Rules: PC-BR-133, PC-BR-302, PC-BR-303, PC-BR-305,
  PC-BR-306, PC-BR-307, PC-BR-309, PC-BR-310, PC-BR-325.

  Scenario: Upgrading alone declares no surveys
    Given the app never declared surveys and never opted in to lead forms
    When the app builds a decision request
    Then the request has no interactiveExperience extension
    And surveys are reported as not enabled

  Scenario: An app that opted in to lead forms only sends exactly what it sent before
    Given the app opted in to lead forms with a provider holding email, fullName and phone
    And the app never declared surveys
    When the app builds a decision request
    Then the interactiveExperience extension is the one in request-supported-with-keys.json, with no supportedTypes

  Scenario: An app that declared surveys only lists surveys and holds no values
    Given the app declared surveys and never opted in to lead forms
    When the app builds a decision request
    Then the interactiveExperience extension is supported, with no attribute keys, and lists preference_collector only

  Scenario: The request of an app that declared surveys only is the contract's
    Given the app declared surveys and never opted in to lead forms
    When the app builds a decision request
    Then the request is the one in request-types-survey-only.json

  Scenario: An app that declared both lists lead forms first, then surveys
    Given the app opted in to lead forms with a provider holding email
    And the app declared surveys
    When the app builds a decision request
    Then the interactiveExperience extension carries email and lists lead_generation, then preference_collector

  Scenario: Withdrawing the survey declaration returns to the lead-form request
    Given the app opted in to lead forms with a provider holding email
    And the app declared surveys and then withdrew the declaration
    When the app builds a decision request
    Then the interactiveExperience extension has no supportedTypes

  Scenario: A platform without a secure form view declares no surveys
    Given the app declared surveys on a platform without a secure form view
    When the app builds a decision request
    Then the request has no interactiveExperience extension
    And surveys are reported as not enabled

  Scenario: Every copy of the SDK shares the survey declaration
    Given the app declared surveys on one copy of the SDK
    When another copy builds a decision request
    Then that request lists preference_collector

  Scenario: A survey descriptor is a form experience, and the existing enum still reads it as unsupported
    Given a response whose second creative carries the preference_collector descriptor of creative-descriptor-preference-collector.json
    When the app decodes the response
    Then that creative's formExperience is a preferenceCollector form with the descriptor's ids and expiry and no prefill keys
    And its interactiveExperience is unsupported with type preference_collector
    And the sibling creatives decode unchanged

  Scenario: A Lead Generation descriptor is also a form experience, and the existing enum is unchanged
    Given a response whose creative carries the lead_generation descriptor of creative-descriptor.json
    When the app decodes the response
    Then that creative's formExperience is a leadGeneration form with the descriptor's ids, expiry and prefill keys
    And its interactiveExperience is the same leadGeneration value as before

  Scenario Outline: An unknown or malformed descriptor gives no form experience and never breaks the response
    Given a response whose middle creative carries <descriptor>
    When the app decodes the response
    Then that creative's formExperience is nil
    And the response and its sibling creatives decode normally

    Examples:
      | descriptor                                       |
      | a descriptor of an unknown type "quiz"           |
      | a preference_collector descriptor with no formId |
      | a preference_collector descriptor over http      |
      | a descriptor that is not an object               |
      | a descriptor with no type                        |

  Scenario: The form type is open, so a new type never breaks an app's switch
    Given the form type "quiz" that this SDK does not know
    Then it equals neither leadGeneration nor preferenceCollector
    And it encodes as its wire name

  Scenario: The preparation token never appears in debug output
    Given a decoded survey form experience
    When it is printed, debug-printed or reflected
    Then the preparation token does not appear
