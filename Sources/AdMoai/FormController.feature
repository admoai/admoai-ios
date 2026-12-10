Feature: One general entry point opens a survey through the existing form controller and surface
  As a publisher's tech team
  I want to open a survey creative the same way I open a lead form, without giving the SDK any value
  So that my app shows surveys only once I declared them, and my lead-form integration keeps working unchanged

  makeFormController(for:presentation:) is the general entry point; makeLeadFormController keeps
  working unchanged for lead forms. A survey page asks the app for no values: no prefill is
  exchanged and the form is ready as soon as the page is activated. The receipt of a completed
  survey is its response id, never an answer. Rules: PC-BR-145, PC-BR-146, PC-BR-147, PC-BR-150,
  PC-BR-302, PC-BR-306, PC-BR-307, PC-BR-312, PC-BR-314, PC-BR-325.

  Scenario: An app that did not declare surveys gets no controller for a survey creative
    Given the app opted in to lead forms only
    When the app asks for a controller for a survey creative
    Then it gets none

  Scenario: An app that declared surveys gets a survey controller without a value provider
    Given the app declared surveys and never opted in to lead forms
    When the app asks for a controller for a survey creative
    Then it gets a controller whose form type is preferenceCollector

  Scenario: A platform without a secure form view gets no survey controller
    Given the app declared surveys on a platform without a secure form view
    When the app asks for a controller for a survey creative
    Then it gets none

  Scenario: A creative without a usable form gets no controller
    Given the app declared surveys and opted in to lead forms
    When the app asks for a controller for a creative with no descriptor, an unknown type or a malformed descriptor
    Then it gets none

  Scenario: A lead creative opens through the general entry point exactly as through the lead-form one
    Given the app opted in to lead forms with a provider holding email
    When the app opens a lead creative through the general entry point
    Then the page is sent the same prefill and the controller passes through the same states as through makeLeadFormController

  Scenario: A survey is ready as soon as the page is activated, with no prefill exchanged
    Given a survey controller whose page answered prepared
    When the app opens it and the page answers activated as a survey
    Then the controller is ready to show
    And no prefill message was sent to the page

  Scenario: Showing a survey tells the page it became visible
    Given an activated survey controller
    When its surface becomes visible
    Then the page hears became_visible and the controller is visible

  Scenario: A completed survey carries its response id as the receipt, never an answer
    Given a visible survey controller
    When the page reports submitting and then submitted with a response id
    Then the controller is submitted and its state's responseId is that id

  Scenario Outline: A page of another type than its descriptor is never shown
    Given a <descriptor> controller
    When its page answers <message>
    Then the controller fails with bridge_error and cannot be retried

    Examples:
      | descriptor | message                          |
      | survey     | activated as a lead form         |
      | lead form  | activated as a survey            |
      | survey     | submitted with a lead id         |
      | lead form  | submitted with a response id     |

  Scenario: A submitted message with both or neither receipt id is refused
    When the page sends submitted with both leadId and responseId, or with neither
    Then the bridge refuses the message

  Scenario: Withdrawing the survey declaration disposes live surveys and leaves lead forms alone
    Given a live survey controller and a live lead-form controller
    When the app withdraws the survey declaration
    Then the survey controller is disposed and the lead-form controller is not

  Scenario: A survey created after the declaration was withdrawn is disposed at once
    Given the app withdrew the survey declaration while a survey controller was being created
    When the controller registers
    Then it is disposed and never loads a page
    And a lead-form controller created at the same time is not affected

  Scenario: Repeated open and a tap before preparation ends reuse the same survey page
    Given a survey controller that is still preparing
    When the app opens it twice
    Then the page is loaded once and activated once
