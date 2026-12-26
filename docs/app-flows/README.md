# How people use Uvilo, end to end

The main journeys as the app works in December 2026. The images in this folder
are from the flow review of 23 December 2026.

## A clinic starts

1. The owner of a clinic opens **Create your clinic** on uvilo.in and sends the
   clinic name and their details.
2. The request waits on top of **All clinics > Clinics**. The platform owner
   approves or rejects it. An email goes out at each step.
3. The clinic admin signs in and follows the setup: clinic details, hours, team,
   review. New clinics start on the Free plan with every module on. AI stays off
   until the admin turns it on in **Clinic settings**.
   The prescription templates made by Uvilo are there from the first patient. A
   clinic that edits one keeps its own copy.
4. Invited staff set a password from the email, sign in and accept. They get in
   at once with the invited role, if the plan has a free place. Nobody else
   approves them.
5. The admin publishes the **Online booking page** and prints the QR poster.

## A patient visit

1. **Booking.** From the public page or QR poster (no account needed), from the
   patient portal, or by reception. A public booking arrives without a linked
   patient or doctor, so reception completes it first.
2. **Arrival.** Reception checks the patient in or registers a walk-in. Tokens
   follow check-in order. The token screen shows who is called.
3. **Consultation.** The doctor opens the visit from their day, writes the note
   and prescription, orders or records lab results, and signs. An empty
   prescription cannot be signed. Most of it can be tapped: ready templates,
   suggested symptoms, tests, diagnoses and advice, medicines the clinic often
   gives (with the last dose, for adults only), and the patient's last medicines.
4. **After the visit.** The clinic prints or releases the documents. Reception
   makes the invoice, records payment and prints or shares the receipt, or sends an online payment link.
5. **Next step.** Follow-up, treatment plan, vaccination or referral letter.
   Vaccines are chosen from India's schedule by age, then given here or put in
   a referral letter to another place.
   Reminders go only to patients who agreed to them, and one still waiting
   can be cancelled.

## A video visit

Reception opens a booked visit and presses **Make video visit**, which uses
one of the plan's video visits for the month (or a pack visit). The patient
agrees to a short consent, pays first if the clinic set a fee, and joins from
the portal. Without Razorpay Route the fee is paid to the clinic's UPI QR and
staff press **Fee received** before the patient can join. The room opens 15
minutes before the visit and closes 1 hour after it. Calls are not recorded.

## A patient on their own

A patient account works straight away. The patient sees their appointments,
the records the clinic released, bills, messages and consent choices. Requests
(change a visit, correct details, get a copy) go to the clinic for a decision.

## The platform owner

**All clinics** has Overview, Clinics, Accounts, Plans & income, Paid services,
Activity log and All data. **Open workspace** enters one clinic, and every
opening is logged. Deleting a clinic closes it first; it can be restored until
it is deleted for good.

## Known limits

- The server accepts a public booking for a time that is already busy; reception
  resolves it.
- Newer texts exist in English, Hindi and Gujarati; the other languages show
  them in English.
- Decision support and lab reading are the only AI tasks with a screen. The
  server also knows translation and visit summaries, but no page offers them.
