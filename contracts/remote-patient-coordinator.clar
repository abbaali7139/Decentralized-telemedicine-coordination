;; Remote Patient Coordinator Contract
;; Manages telemedicine consultations, specialist matching, and patient care coordination

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-not-specialist (err u105))
(define-constant err-not-patient (err u106))
(define-constant err-consultation-not-pending (err u107))

;; Data Variables
(define-data-var next-patient-id uint u1)
(define-data-var next-specialist-id uint u1)
(define-data-var next-consultation-id uint u1)
(define-data-var next-unit-id uint u1)

;; Data Maps

;; Patient registry
(define-map patients
  { patient-address: principal }
  {
    patient-id: uint,
    name: (string-ascii 100),
    location: (string-ascii 100),
    registered-at: uint,
    active: bool
  }
)

;; Specialist registry
(define-map specialists
  { specialist-address: principal }
  {
    specialist-id: uint,
    name: (string-ascii 100),
    specialization: (string-ascii 50),
    verified: bool,
    registered-at: uint,
    consultations-completed: uint
  }
)

;; Consultation records
(define-map consultations
  { consultation-id: uint }
  {
    patient: principal,
    specialist: principal,
    scheduled-at: uint,
    completed-at: (optional uint),
    status: (string-ascii 20),
    diagnosis: (optional (string-ascii 200)),
    treatment-plan: (optional (string-ascii 200)),
    follow-up-required: bool
  }
)

;; Mobile health units
(define-map mobile-units
  { unit-id: uint }
  {
    location: (string-ascii 100),
    capacity: uint,
    active: bool,
    deployed-at: uint
  }
)

;; Unit assignments
(define-map unit-assignments
  { assignment-id: uint }
  {
    unit-id: uint,
    patient: principal,
    scheduled-at: uint,
    completed: bool
  }
)

;; Patient outcomes
(define-map patient-outcomes
  { patient: principal, consultation-id: uint }
  {
    outcome-status: (string-ascii 50),
    recovery-rate: uint,
    recorded-at: uint,
    notes: (string-ascii 200)
  }
)

;; Read-only functions

(define-read-only (get-patient (patient-address principal))
  (map-get? patients { patient-address: patient-address })
)

(define-read-only (get-specialist (specialist-address principal))
  (map-get? specialists { specialist-address: specialist-address })
)

(define-read-only (get-consultation (consultation-id uint))
  (map-get? consultations { consultation-id: consultation-id })
)

(define-read-only (get-mobile-unit (unit-id uint))
  (map-get? mobile-units { unit-id: unit-id })
)

(define-read-only (get-next-patient-id)
  (ok (var-get next-patient-id))
)

(define-read-only (get-next-consultation-id)
  (ok (var-get next-consultation-id))
)

(define-read-only (is-patient-registered (patient-address principal))
  (is-some (map-get? patients { patient-address: patient-address }))
)

(define-read-only (is-specialist-verified (specialist-address principal))
  (match (map-get? specialists { specialist-address: specialist-address })
    specialist (ok (get verified specialist))
    (ok false)
  )
)

;; Public functions

;; Patient registration
(define-public (register-patient (name (string-ascii 100)) (location (string-ascii 100)))
  (let
    (
      (patient-id (var-get next-patient-id))
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? patients { patient-address: caller })) err-already-exists)
    (map-set patients
      { patient-address: caller }
      {
        patient-id: patient-id,
        name: name,
        location: location,
        registered-at: block-height,
        active: true
      }
    )
    (var-set next-patient-id (+ patient-id u1))
    (ok patient-id)
  )
)

;; Specialist registration
(define-public (register-specialist (name (string-ascii 100)) (specialization (string-ascii 50)))
  (let
    (
      (specialist-id (var-get next-specialist-id))
      (caller tx-sender)
    )
    (asserts! (is-none (map-get? specialists { specialist-address: caller })) err-already-exists)
    (map-set specialists
      { specialist-address: caller }
      {
        specialist-id: specialist-id,
        name: name,
        specialization: specialization,
        verified: false,
        registered-at: block-height,
        consultations-completed: u0
      }
    )
    (var-set next-specialist-id (+ specialist-id u1))
    (ok specialist-id)
  )
)

;; Verify specialist (admin only)
(define-public (verify-specialist (specialist-address principal))
  (let
    (
      (specialist (unwrap! (map-get? specialists { specialist-address: specialist-address }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set specialists
      { specialist-address: specialist-address }
      (merge specialist { verified: true })
    )
    (ok true)
  )
)

;; Schedule consultation
(define-public (schedule-consultation (specialist-address principal) (scheduled-at uint))
  (let
    (
      (consultation-id (var-get next-consultation-id))
      (caller tx-sender)
    )
    (asserts! (is-some (map-get? patients { patient-address: caller })) err-not-patient)
    (asserts! (is-some (map-get? specialists { specialist-address: specialist-address })) err-not-specialist)
    (map-set consultations
      { consultation-id: consultation-id }
      {
        patient: caller,
        specialist: specialist-address,
        scheduled-at: scheduled-at,
        completed-at: none,
        status: "pending",
        diagnosis: none,
        treatment-plan: none,
        follow-up-required: false
      }
    )
    (var-set next-consultation-id (+ consultation-id u1))
    (ok consultation-id)
  )
)

;; Complete consultation (specialist only)
(define-public (complete-consultation 
  (consultation-id uint)
  (diagnosis (string-ascii 200))
  (treatment-plan (string-ascii 200))
  (follow-up-required bool)
)
  (let
    (
      (consultation (unwrap! (map-get? consultations { consultation-id: consultation-id }) err-not-found))
      (specialist (unwrap! (map-get? specialists { specialist-address: tx-sender }) err-not-specialist))
    )
    (asserts! (is-eq (get specialist consultation) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status consultation) "pending") err-consultation-not-pending)
    (map-set consultations
      { consultation-id: consultation-id }
      (merge consultation {
        completed-at: (some block-height),
        status: "completed",
        diagnosis: (some diagnosis),
        treatment-plan: (some treatment-plan),
        follow-up-required: follow-up-required
      })
    )
    (map-set specialists
      { specialist-address: tx-sender }
      (merge specialist { consultations-completed: (+ (get consultations-completed specialist) u1) })
    )
    (ok true)
  )
)

;; Deploy mobile health unit (admin only)
(define-public (deploy-mobile-unit (location (string-ascii 100)) (capacity uint))
  (let
    (
      (unit-id (var-get next-unit-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set mobile-units
      { unit-id: unit-id }
      {
        location: location,
        capacity: capacity,
        active: true,
        deployed-at: block-height
      }
    )
    (var-set next-unit-id (+ unit-id u1))
    (ok unit-id)
  )
)

;; Record patient outcome
(define-public (record-outcome
  (consultation-id uint)
  (outcome-status (string-ascii 50))
  (recovery-rate uint)
  (notes (string-ascii 200))
)
  (let
    (
      (consultation (unwrap! (map-get? consultations { consultation-id: consultation-id }) err-not-found))
    )
    (asserts! (is-eq (get specialist consultation) tx-sender) err-unauthorized)
    (map-set patient-outcomes
      { patient: (get patient consultation), consultation-id: consultation-id }
      {
        outcome-status: outcome-status,
        recovery-rate: recovery-rate,
        recorded-at: block-height,
        notes: notes
      }
    )
    (ok true)
  )
)

;; Cancel consultation
(define-public (cancel-consultation (consultation-id uint))
  (let
    (
      (consultation (unwrap! (map-get? consultations { consultation-id: consultation-id }) err-not-found))
    )
    (asserts! 
      (or 
        (is-eq (get patient consultation) tx-sender)
        (is-eq (get specialist consultation) tx-sender)
      )
      err-unauthorized
    )
    (asserts! (is-eq (get status consultation) "pending") err-invalid-status)
    (map-set consultations
      { consultation-id: consultation-id }
      (merge consultation { status: "cancelled" })
    )
    (ok true)
  )
)

;; Update patient profile
(define-public (update-patient-location (new-location (string-ascii 100)))
  (let
    (
      (patient (unwrap! (map-get? patients { patient-address: tx-sender }) err-not-found))
    )
    (map-set patients
      { patient-address: tx-sender }
      (merge patient { location: new-location })
    )
    (ok true)
  )
)

;; Deactivate mobile unit (admin only)
(define-public (deactivate-mobile-unit (unit-id uint))
  (let
    (
      (unit (unwrap! (map-get? mobile-units { unit-id: unit-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set mobile-units
      { unit-id: unit-id }
      (merge unit { active: false })
    )
    (ok true)
  )
)


;; title: remote-patient-coordinator
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

