;; Auto Follow-up Escalator Contract
;; Increases urgency every 48h until both parties resign

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-resolved (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-urgency (err u104))
(define-constant err-too-soon (err u105))

;; Escalation interval: 48 hours in blocks (assuming ~10 min blocks = 288 blocks)
(define-constant escalation-interval u288)
(define-constant max-urgency-level u10)

;; Data Variables
(define-data-var email-counter uint u0)

;; Email thread data structure
(define-map emails
  { email-id: uint }
  {
    sender: principal,
    recipient: principal,
    subject-hash: (buff 32),
    urgency-level: uint,
    last-escalation-block: uint,
    created-at: uint,
    resolved: bool,
    resolution-block: (optional uint)
  }
)

;; User email tracking
(define-map user-emails
  { user: principal, email-id: uint }
  { active: bool }
)

;; Escalation history
(define-map escalation-log
  { email-id: uint, escalation-count: uint }
  {
    escalated-at: uint,
    previous-urgency: uint,
    new-urgency: uint
  }
)

;; Statistics tracking
(define-map user-stats
  { user: principal }
  {
    total-emails: uint,
    resolved-emails: uint,
    active-emails: uint
  }
)

;; Read-only functions

(define-read-only (get-email-status (email-id uint))
  (ok (map-get? emails { email-id: email-id }))
)

(define-read-only (get-user-stats (user principal))
  (ok (map-get? user-stats { user: user }))
)

(define-read-only (is-escalation-due (email-id uint))
  (match (map-get? emails { email-id: email-id })
    email-data
      (let (
        (blocks-since-last (- stacks-block-height (get last-escalation-block email-data)))
      )
        (ok (>= blocks-since-last escalation-interval))
      )
    (err err-not-found)
  )
)

(define-read-only (calculate-urgency-multiplier (urgency uint))
  (ok (* urgency u10))
)

(define-read-only (get-escalation-history (email-id uint) (escalation-num uint))
  (ok (map-get? escalation-log { email-id: email-id, escalation-count: escalation-num }))
)

(define-read-only (is-user-authorized (email-id uint) (user principal))
  (match (map-get? emails { email-id: email-id })
    email-data
      (ok (or 
        (is-eq user (get sender email-data))
        (is-eq user (get recipient email-data))
      ))
    (err err-not-found)
  )
)

;; Public functions

(define-public (register-email (sender principal) (recipient principal) (subject-hash (buff 32)) (initial-urgency uint))
  (let (
    (email-id (+ (var-get email-counter) u1))
  )
    (asserts! (<= initial-urgency max-urgency-level) err-invalid-urgency)
    
    ;; Create email record
    (map-set emails
      { email-id: email-id }
      {
        sender: sender,
        recipient: recipient,
        subject-hash: subject-hash,
        urgency-level: initial-urgency,
        last-escalation-block: stacks-block-height,
        created-at: stacks-block-height,
        resolved: false,
        resolution-block: none
      }
    )
    
    ;; Track for sender
    (map-set user-emails
      { user: sender, email-id: email-id }
      { active: true }
    )
    
    ;; Track for recipient
    (map-set user-emails
      { user: recipient, email-id: email-id }
      { active: true }
    )
    
    ;; Update sender stats
    (update-user-stats-on-register sender)
    
    ;; Update recipient stats
    (update-user-stats-on-register recipient)
    
    ;; Increment counter
    (var-set email-counter email-id)
    
    (ok email-id)
  )
)

(define-public (escalate-urgency (email-id uint))
  (let (
    (email-data (unwrap! (map-get? emails { email-id: email-id }) err-not-found))
    (current-urgency (get urgency-level email-data))
    (blocks-since-last (- stacks-block-height (get last-escalation-block email-data)))
  )
    ;; Check if email is resolved
    (asserts! (not (get resolved email-data)) err-already-resolved)
    
    ;; Check if enough time has passed
    (asserts! (>= blocks-since-last escalation-interval) err-too-soon)
    
    ;; Check if max urgency reached
    (asserts! (< current-urgency max-urgency-level) err-invalid-urgency)
    
    ;; Calculate new urgency
    (let (
      (new-urgency (+ current-urgency u1))
      (escalation-count (get-email-escalation-count email-id))
    )
      ;; Update email with new urgency
      (map-set emails
        { email-id: email-id }
        (merge email-data {
          urgency-level: new-urgency,
          last-escalation-block: stacks-block-height
        })
      )
      
      ;; Log escalation
      (map-set escalation-log
        { email-id: email-id, escalation-count: (+ escalation-count u1) }
        {
          escalated-at: stacks-block-height,
          previous-urgency: current-urgency,
          new-urgency: new-urgency
        }
      )
      
      (ok new-urgency)
    )
  )
)

(define-public (mark-resolved (email-id uint))
  (let (
    (email-data (unwrap! (map-get? emails { email-id: email-id }) err-not-found))
  )
    ;; Verify caller is authorized
    (asserts! (or 
      (is-eq tx-sender (get sender email-data))
      (is-eq tx-sender (get recipient email-data))
    ) err-unauthorized)
    
    ;; Check if already resolved
    (asserts! (not (get resolved email-data)) err-already-resolved)
    
    ;; Update email status
    (map-set emails
      { email-id: email-id }
      (merge email-data {
        resolved: true,
        resolution-block: (some stacks-block-height)
      })
    )
    
    ;; Update user stats
    (update-user-stats-on-resolve (get sender email-data))
    (update-user-stats-on-resolve (get recipient email-data))
    
    (ok true)
  )
)

(define-public (update-subject-hash (email-id uint) (new-subject-hash (buff 32)))
  (let (
    (email-data (unwrap! (map-get? emails { email-id: email-id }) err-not-found))
  )
    ;; Verify caller is sender
    (asserts! (is-eq tx-sender (get sender email-data)) err-unauthorized)
    
    ;; Update subject hash
    (map-set emails
      { email-id: email-id }
      (merge email-data { subject-hash: new-subject-hash })
    )
    
    (ok true)
  )
)

;; Private functions

(define-private (update-user-stats-on-register (user principal))
  (match (map-get? user-stats { user: user })
    stats
      (map-set user-stats
        { user: user }
        {
          total-emails: (+ (get total-emails stats) u1),
          resolved-emails: (get resolved-emails stats),
          active-emails: (+ (get active-emails stats) u1)
        }
      )
    ;; Initialize stats if not exists
    (map-set user-stats
      { user: user }
      {
        total-emails: u1,
        resolved-emails: u0,
        active-emails: u1
      }
    )
  )
)

(define-private (update-user-stats-on-resolve (user principal))
  (match (map-get? user-stats { user: user })
    stats
      (map-set user-stats
        { user: user }
        {
          total-emails: (get total-emails stats),
          resolved-emails: (+ (get resolved-emails stats) u1),
          active-emails: (- (get active-emails stats) u1)
        }
      )
    ;; Should not happen, but handle gracefully
    true
  )
)

(define-private (get-email-escalation-count (email-id uint))
  (let (
    (result (fold check-escalation-exists (list u1 u2 u3 u4 u5 u6 u7 u8 u9 u10) { email-id: email-id, count: u0 }))
  )
    ;; Return count from fold result
    (get count result)
  )
)

(define-private (check-escalation-exists (escalation-num uint) (context { email-id: uint, count: uint }))
  (match (map-get? escalation-log { email-id: (get email-id context), escalation-count: escalation-num })
    log-entry
      { email-id: (get email-id context), count: escalation-num }
    context
  )
)

;; Helper function to get count from fold result
(define-private (get-count-from-fold (result { email-id: uint, count: uint }))
  (get count result)
)

;; title: auto-followup-escalator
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

