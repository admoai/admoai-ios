Feature: Every tracking event says how long its ad took to arrive
  As a publisher's tech team
  I want the SDK to time each ad request and report that time with the events of the ad it brought
  So that Admoai can see how long ads take on real devices, without my app doing anything and without any change to what I call

  The SDK measures the network time of each ad request and gives each answer a random id. Both
  travel on the first-party tracking events of that answer as sdk_decision_latency_ms and
  sdk_decision_request_id. Nothing is added to the public API and nothing is logged.

  # BR-1
  Scenario: an ad request is timed from handing it to the network until its body is complete
    Given the network takes 300 ms to deliver the body of a decision answer
    When the app requests ads
    Then the answer's latency is at least 300 whole milliseconds
    And the time the SDK later spends reading the body is not part of it

  # BR-2
  Scenario: an answer that did not arrive intact is not timed
    Given a decision request that ends in an error status, a network error, a timeout, a cancellation or a body that cannot be read
    When the app requests ads
    Then the request fails as it always did
    And the SDK remembers no latency and no request id for it

  # BR-3
  Scenario: every answer gets its own request id
    Given the app receives two decision answers
    Then each answer has a lowercase, hyphenated UUID v4 as its request id
    And the two ids are different

  # BR-4
  Scenario: every first-party event of an answer carries its latency and request id
    Given an answer with impressions, clicks, custom events, video events, a completion, pins and slides
    When the app fires any of those events through the SDK
    Then the address sent ends with sdk_decision_latency_ms and sdk_decision_request_id of that answer
    And the address the engine served, token included, is sent byte for byte before them
    And pin and slide views are still sent once each

  # BR-5
  Scenario: lead form events carry the pair of the answer that carried the form
    Given a lead form that came in an answer with a latency and a request id
    When the form reports an event and the report has to be retried
    Then every attempt sends the same address, carrying that latency and request id
    And a form that did not come from a timed answer sends its addresses unchanged

  # BR-5b
  Scenario: a lead form event also carries how long the form took to load
    Given a lead form whose page took 1234 ms from the start of its latest load to its prepared message
    When the form reports an event
    Then the address also carries sdk_form_load_latency_ms=1234
    And a form that never became prepared sends the latency and request id without it
    And a form whose page reloaded by itself sends the latency and request id without it

  # BR-6
  Scenario: an address the app fires itself carries the pair only when it belongs to one answer
    Given the SDK remembers the first-party addresses of recent answers for 30 minutes, up to 1000 of them
    When the app fires an address through fireTracking
    Then the pair of its answer is added if exactly one remembered answer holds that address
    And an unknown address, an expired one, or one that two live answers share is fired unchanged
    And each answer's hold on an address expires on its own

  # BR-7
  Scenario: third-party trackers, exported requests and addresses that already hold a value are never changed
    Given an answer whose creative lists third-party trackers
    When the app fires an impression or a click
    Then the agency's addresses are sent exactly as configured
    And the request the app exports with getHttpRequest carries no timing value
    And an address that already holds one of the three values is sent unchanged

  # BR-13
  Scenario: the values are never logged
    Given a model that holds the pair of its answer
    When the app prints or logs that model
    Then neither the latency nor the request id appears in what is printed

  # Equality
  Scenario: the pair is not part of what makes two tracking models equal
    Given two tracking models with the same beacons that came from two different answers
    Then the app sees them as equal
