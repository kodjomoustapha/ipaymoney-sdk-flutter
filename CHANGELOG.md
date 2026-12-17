## 0.1.0

### Breaking changes
- Migrate to `package:material_ui` (Flutter 3.47 moved the Material library out of `package:flutter`). The SDK now needs Dart 3.13 and Flutter 3.47 or later.
- Remove Riverpod (and `random_string`, `build_runner`, `riverpod_generator`): the SDK no longer imposes a Riverpod version on host apps. `IpayConsumer` and `IpayVisaMasterCard` are now plain `StatefulWidget`s.
- An unknown payment status is now reported as `failed` (it used to be `success`).

### Fixes
- Fix: a failed payment request was retried automatically (up to 10 times, Riverpod 3 default), each time with a new transaction id. Each request is now sent once, and "Réessayer" reuses the same `transaction_id`.
- Fix: an unknown payment status (`cancelled`, `expired`, …) was reported as a success. Only `succeeded` is a success now.
- Fix: the callback now always carries `transaction_id`, and `reference` / `public_reference` once known, for failures, timeouts and back presses too.
- Fix: a card payment that needs no 3-D Secure closed without calling the callback; it now follows the payment status.
- Fix: a failed 3-D Secure challenge left the user on the page with no callback; every outcome is reported, and the page has a close button.
- Fix: the 3-D Secure URL parameters are now URL-encoded.
- Fix: a non-JSON error body (an HTML gateway page) is reported as an `IpayPaymentException`.

### Changes
- Redesign every view on one style (`IpayStyle`): the loading and error steps now use the same sheet (or card dialog) as the payment status, the form loses its nested card, and all main buttons share one look, with dark text on the lime for contrast. Labels are harmonised ("Carte bancaire", "Nita en ligne", "Payer 1 500 FCFA"), the success screen falls back to the reference when there is no public one, the CVV is hidden, and the card fields offer autofill.
- Update `http` to ^1.7.0 and `webview_flutter` to ^4.14.1.
- Add `IpayApi` (one request per call, injectable `http.Client`) and tests.

## 0.0.42
- add possibilty to copy reference to clipboard 

## 0.0.41
- fix: conditionally display timeout message in payment confirmation

## 0.0.40
- Add customizable timeout message (`paymentTimeoutMsg`) and icon (`paymentTimeoutIcon`) for `IpayPayments`, `IpayConsumer` and `IpayPaymentsWidget`
- Add dedicated timeout state (`TransactionStatus.timeout`) separate from failure state
- Redesign `IpayConsumer` bottom sheet with modern UI, animations and color-coded states
- Fix `_checkStatus` polling logic (use `>=` instead of `==` for retry counter)
- Fix `consecutiveRetries` not resetting on successful poll response
- Fix `BuildContext` async gap in payment handlers
- Fix hardcoded country prefix — now uses extensible `countryPrefixes` map
- Fix HTTP GET request sending a body (now body-less)
- Fix phone validator to support Benin prefixes (4x, 5x, 6x)
- Fix Flutter SDK constraint (`>=3.10.0`)
- Add `IpayPaymentException` for structured API error handling
- Secure `Payment.toString()` to hide sensitive fields (authorization, pan, cvv, msisdn)
- Add `@Deprecated` alias for `transationId` typo → `transactionId`

## 0.0.39
- refactor
## 0.0.38
- fix
## 0.0.37
- Add MyNita (Paiement En Ligne Nita) payment method support
- Add IpayPaymentsWidget for complete UI payment integration with payment method selection
- Add payment input formatting and validation (phone number, card number, expiry date, amount, CVV)
- Add payment method visibility controls (show/hide specific payment providers)
- Add optional pre-filled amount field in widget
- Refactor payment providers to use FutureProvider.family for better parameter handling
- Include BuildContext in callback function for better UI feedback
- Enhance README documentation with detailed integration examples
- Add payment assets management for all payment methods
- Improve UI/UX with animations and better form validation

## 0.0.36
- Upgrade dependencies
- Added news parameters : transationId, paymentSucceededMsg, paymentFailedMsg


## 0.0.35
- Upgrade dependencies

## 0.0.34
- Upgrade packages
- Some improvements

## 0.0.33
- Add AmanaTa & BOA payment method

## 0.0.32
- Fix Visa/Mastercard payment not working

## 0.0.31
- Upgrade packages

## 0.0.30
- Upgrade packages
- Refactor code
- Some fix

## 0.0.29
- Upgrade packages
- Minor fix
- Rearrange UI

## 0.0.28

- Fix Visa/MasterCard payment error
- Added referencePrefix (That let you track the type of the transaction)
## 0.0.27

- Update dependencies
## 0.0.26

- Fix payment enquiry, update some dependencies & remove some unnecessary code 
## 0.0.25

- Update some dependencies & code refactor
