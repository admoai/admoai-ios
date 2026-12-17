Feature: A survey reports each step once, expires before a dead tap, and recovers only what was saved
  As a publisher's tech team
  I want the survey controller to report step progress, tell my app when a survey can no longer open, and fail safely on network or renderer loss
  So that the advertiser's step counts are right, no tap is billed on a survey that cannot open, and my app never shows a broken survey

  Step URLs arrive in survey-only step_event messages after activated; the SDK fires the URL the
  page gave for a step when the page reports form_stage_reach with that stepId, at most once per
  form instance, and never adds anything to the URL but the timing values every form event
  carries. A survey that is not activated by the descriptor's deadline moves itself to expired;
  it never prepares again. Lead forms keep their behaviour. Contract: admoai/adhub F2 note §3–§4.
  Rules: PC-BR-143, PC-BR-153, PC-BR-163, PC-BR-167, PC-BR-185, PC-BR-311, PC-BR-312, PC-BR-313,
  PC-BR-316, PC-BR-322. Pre-mortem: PM-13, PM-34.

  Scenario: Each step's URL is fired once when the page reports the step reached
    Given an activated survey whose page sent step_event for steps 1 and 2
    When the page reports form_stage_reach for step 1, then step 2, then step 1 again
    Then the URL of step 1 and the URL of step 2 are each fired once, with the form events' timing values

  Scenario: A step the page never announced is dropped, never fatal
    Given an activated survey whose page sent step_event for step 1
    When the page reports form_stage_reach for an unknown step
    Then nothing is fired and the survey stays visible

  Scenario: A repeated step_event keeps the first URL
    Given an activated survey whose page sent step_event for step 1 twice with different URLs
    When the page reports form_stage_reach for step 1
    Then the first URL is fired, once

  Scenario: A reloaded page replaces the step URLs but never fires a step twice
    Given a survey that fired step 1 and whose page was activated again with new step_event URLs
    When the page reports form_stage_reach for step 1 and for step 2
    Then step 1 is not fired again and step 2 is fired with its new URL

  Scenario: A lead form never fires step events
    Given an activated lead form
    When the page sends step_event and form_stage_reach
    Then nothing is fired and the lead form behaves as before

  Scenario: A survey not opened by its deadline expires by itself, so its tap is never billed
    Given a prepared survey that was never opened
    When the descriptor's deadline passes in the foreground
    Then the controller moves to expired without any call from the app
    And its page is released and it never prepares again

  Scenario: A survey whose deadline passed while the app was away expires when the app comes back
    Given a prepared survey that was never opened
    When the app spends longer than the deadline in the background and comes back
    Then the survey moves to expired at once, without a tap

  Scenario: Time in the background still counts towards a survey's deadline
    Given a prepared survey that was never opened
    When the app spends part of the deadline in the background and comes back
    Then the survey expires when the rest of the deadline has passed in the foreground

  Scenario: An opened survey is governed by its session, not by the preparation deadline
    Given a survey that was activated before its deadline
    When the preparation deadline passes
    Then the survey does not expire by itself

  Scenario: A survey whose timer wakes before the deadline still expires at the deadline
    Given a prepared survey that was never opened
    When its timer wakes just before the descriptor's deadline
    Then the survey waits for the rest and moves to expired at the deadline

  Scenario: A survey tapped at its deadline expires instead of opening
    Given a prepared survey whose deadline has just passed
    When the app calls open for the viewer's tap
    Then the survey moves to expired and the page is never asked to activate

  Scenario: A survey tapped while preparing that becomes ready after its deadline expires
    Given the viewer tapped a survey that was still preparing
    When the page becomes ready after the descriptor's deadline
    Then the survey moves to expired and the page is never asked to activate

  Scenario: A tapped survey is judged by open, not by its own expiry
    Given a prepared survey the viewer tapped, so the app called open
    When the descriptor's deadline passes before the page answers activated
    Then the survey does not expire by itself

  Scenario: The lead opt-out closes lead forms and leaves surveys open
    Given a live survey and a live lead form
    When the app opts out of lead forms
    Then the lead form is disposed and the survey is not
    And a user change still disposes the survey

  Scenario: A lead form keeps expiring only when the app calls it
    Given a prepared lead form that was never opened
    When the descriptor's deadline passes
    Then the lead form is still prepared until the app calls open, which moves it to expired

  Scenario: Offline at preparation gives a retryable failure and keeps the app usable
    Given a survey whose page cannot load because the device is offline
    When the app prepares it
    Then the controller fails with temporary_failure and can be retried, and retrying loads the same page

  Scenario: A lost submit answer is recovered by the page, never by a new session
    Given a visible survey that reported submitting
    When the page reports submit_failed as retryable
    Then the controller is visible again on the same page and no new page is loaded

  Scenario: A survey whose renderer is lost after activation fails safely
    Given a visible survey
    When its web content process ends
    Then the controller fails with renderer_gone and cannot be retried, and nothing is kept on the device

  Scenario: Hiding and showing a survey counts no second open
    Given a visible survey
    When its surface is hidden and shown again
    Then the page hears became_hidden then became_visible, and form_open is fired once

  # Reopening a survey (PC-BR-143, PC-BR-164, PC-BR-165, PC-BR-166, PC-BR-175). The serve's 15-minute
  # deadline ends only a survey this SDK has never opened. Once one is opened, its session belongs to
  # the engine: a new controller on the same creative loads the same form instance, and the page shows
  # the saved answers, or the engine's own expiry 60 minutes from the first open. The SDK keeps no
  # 60-minute timer of its own.

  Scenario: An opened survey reopens with a new controller after the serve deadline
    Given a survey that was opened, reached its first step, and was disposed
    When the app makes a new controller for the same creative 20 minutes after the serve and the viewer taps
    Then the new controller loads the same launch address and form instance, is never expired, and is shown

  Scenario: A survey never opened expires after the serve deadline as before
    Given a survey creative this SDK never opened
    When the app makes a controller for it 16 minutes after the serve and the viewer taps
    Then the controller is expired and loads nothing

  Scenario: A survey tapped but never activated is not an opened survey
    Given a survey that was tapped and disposed before the page activated it
    When the app makes a new controller for the same creative after the serve deadline and the viewer taps
    Then the controller is expired and loads nothing

  Scenario: A user change forgets which surveys were opened
    Given a survey that was opened and disposed
    When the signed-in user changes and the app makes a new controller for the same creative after the serve deadline
    Then the controller is expired and loads nothing

  Scenario: An activation after a user change does not mark the survey opened
    Given a tapped survey whose page has not activated it yet
    When the signed-in user changes and the page then reports the survey activated, before its disposal runs
    Then a new controller for the same creative after the serve deadline is expired and loads nothing

  Scenario: An activation after surveys were withdrawn does not mark the survey opened
    Given a tapped survey whose page has not activated it yet
    When surveys are withdrawn and the page then reports the survey activated, before its disposal runs
    Then a new controller for the same creative after the serve deadline, surveys declared again, is expired and loads nothing

  Scenario: A reopened survey ends only when the page reports the engine's expiry
    Given a new controller on an opened survey, 75 minutes after the serve
    When the page prepares, the viewer taps, and the page reports prepare_failed with expired
    Then the controller is prepared and activating until the page's answer, then expired

  Scenario: A survey hidden without being disposed shows again after the serve deadline
    Given a visible survey
    When its surface is hidden, 20 minutes pass, and it is shown again
    Then it is visible on the same page, with no new load and no expiry

  Scenario: A lead form is never reopened past its deadline
    Given a lead form that was opened and disposed
    When the app makes a new controller for the same creative after the deadline and the viewer taps
    Then the controller is expired and loads nothing
