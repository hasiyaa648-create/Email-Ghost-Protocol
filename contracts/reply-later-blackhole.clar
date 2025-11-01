;; Reply Later Blackhole Contract
;; Predicts which emails enter a permanent maybe

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-invalid-score (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-already-classified (err u204))

;; Prediction thresholds
(define-constant low-risk-threshold u30)
(define-constant medium-risk-threshold u60)
(define-constant high-risk-threshold u80)
(define-constant blackhole-threshold u90)
(define-constant max-prediction-score u100)

;; Time constants (in blocks)
(define-constant quick-response-window u144) ;; 24 hours
(define-constant normal-response-window u288) ;; 48 hours
(define-constant slow-response-window u576) ;; 96 hours

;; Data Variables
(define-data-var email-counter uint u0)
(define-data-var total-predictions uint u0)
(define-data-var accurate-predictions uint u0)

;; Email tracking data structure
(define-map tracked-emails
  { email-id: uint }
  {
    sender: principal,
    recipient: principal,
    subject-hash: (buff 32),
    prediction-score: uint,
    risk-level: (string-ascii 20),
    registered-at: uint,
    last-updated: uint,
    deferral-count: uint,
    in-blackhole: bool,
    response-received: bool,
    response-time: (optional uint)
  }
)

;; Sender behavior patterns
(define-map sender-patterns
  { sender: principal }
  {
    total-emails-sent: uint,
    emails-ignored: uint,
    average-response-time: uint,
    reliability-score: uint
  }
)

;; Recipient behavior patterns  
(define-map recipient-patterns
  { recipient: principal }
  {
    total-emails-received: uint,
    emails-responded: uint,
    emails-deferred: uint,
    average-deferral-count: uint,
    responsiveness-score: uint
  }
)

;; Prediction history
(define-map prediction-log
  { email-id: uint, update-count: uint }
  {
    updated-at: uint,
    old-score: uint,
    new-score: uint,
    reason: (string-ascii 50)
  }
)

;; Subject pattern tracking
(define-map subject-patterns
  { subject-hash: (buff 32) }
  {
    occurrence-count: uint,
    blackhole-count: uint,
    average-score: uint
  }
)

;; Read-only functions

(define-read-only (get-email-prediction (email-id uint))
  (ok (map-get? tracked-emails { email-id: email-id }))
)

(define-read-only (get-sender-reliability (sender principal))
  (ok (map-get? sender-patterns { sender: sender }))
)

(define-read-only (get-recipient-responsiveness (recipient principal))
  (ok (map-get? recipient-patterns { recipient: recipient }))
)

(define-read-only (is-in-blackhole (email-id uint))
  (match (map-get? tracked-emails { email-id: email-id })
    email-data
      (ok (get in-blackhole email-data))
    (err err-not-found)
  )
)

(define-read-only (get-risk-classification (prediction-score uint))
  (ok
    (if (>= prediction-score blackhole-threshold)
      "critical"
      (if (>= prediction-score high-risk-threshold)
        "high"
        (if (>= prediction-score medium-risk-threshold)
          "medium"
          "low"
        )
      )
    )
  )
)

(define-read-only (get-prediction-accuracy)
  (let (
    (total (var-get total-predictions))
    (accurate (var-get accurate-predictions))
  )
    (if (> total u0)
      (ok (/ (* accurate u100) total))
      (ok u0)
    )
  )
)

(define-read-only (get-subject-pattern-stats (subject-hash (buff 32)))
  (ok (map-get? subject-patterns { subject-hash: subject-hash }))
)

(define-read-only (calculate-blackhole-probability (email-id uint))
  (match (map-get? tracked-emails { email-id: email-id })
    email-data
      (let (
        (score (get prediction-score email-data))
        (deferrals (get deferral-count email-data))
      )
        (ok (+ score (* deferrals u5)))
      )
    (err err-not-found)
  )
)

;; Public functions

(define-public (register-email-for-prediction (sender principal) (recipient principal) (subject-hash (buff 32)))
  (let (
    (email-id (+ (var-get email-counter) u1))
    (initial-score (calculate-initial-prediction sender recipient subject-hash))
    (risk-level (unwrap-panic (get-risk-classification initial-score)))
  )
    ;; Create email tracking record
    (map-set tracked-emails
      { email-id: email-id }
      {
        sender: sender,
        recipient: recipient,
        subject-hash: subject-hash,
        prediction-score: initial-score,
        risk-level: risk-level,
        registered-at: stacks-block-height,
        last-updated: stacks-block-height,
        deferral-count: u0,
        in-blackhole: false,
        response-received: false,
        response-time: none
      }
    )
    
    ;; Update sender patterns
    (update-sender-pattern-on-register sender)
    
    ;; Update recipient patterns
    (update-recipient-pattern-on-register recipient)
    
    ;; Update subject patterns
    (update-subject-pattern subject-hash initial-score)
    
    ;; Increment counter
    (var-set email-counter email-id)
    
    ;; Log prediction
    (map-set prediction-log
      { email-id: email-id, update-count: u0 }
      {
        updated-at: stacks-block-height,
        old-score: u0,
        new-score: initial-score,
        reason: "initial-registration"
      }
    )
    
    (ok email-id)
  )
)

(define-public (record-deferral (email-id uint))
  (let (
    (email-data (unwrap! (map-get? tracked-emails { email-id: email-id }) err-not-found))
    (current-score (get prediction-score email-data))
    (new-deferral-count (+ (get deferral-count email-data) u1))
  )
    ;; Verify caller is authorized
    (asserts! (is-eq tx-sender (get recipient email-data)) err-unauthorized)
    
    ;; Calculate new score (increase by 15 per deferral)
    (let (
      (score-increase u15)
      (new-score (if (> (+ current-score score-increase) max-prediction-score)
                    max-prediction-score
                    (+ current-score score-increase)))
      (new-risk-level (unwrap-panic (get-risk-classification new-score)))
      (update-count (get-update-count email-id))
    )
      ;; Update email data
      (map-set tracked-emails
        { email-id: email-id }
        (merge email-data {
          prediction-score: new-score,
          risk-level: new-risk-level,
          last-updated: stacks-block-height,
          deferral-count: new-deferral-count,
          in-blackhole: (>= new-score blackhole-threshold)
        })
      )
      
      ;; Log the update
      (map-set prediction-log
        { email-id: email-id, update-count: (+ update-count u1) }
        {
          updated-at: stacks-block-height,
          old-score: current-score,
          new-score: new-score,
          reason: "deferral-recorded"
        }
      )
      
      ;; Update recipient patterns
      (update-recipient-on-deferral (get recipient email-data))
      
      (ok new-score)
    )
  )
)

(define-public (record-response (email-id uint))
  (let (
    (email-data (unwrap! (map-get? tracked-emails { email-id: email-id }) err-not-found))
    (response-time (- stacks-block-height (get registered-at email-data)))
  )
    ;; Verify caller is authorized
    (asserts! (is-eq tx-sender (get recipient email-data)) err-unauthorized)
    
    ;; Verify not already responded
    (asserts! (not (get response-received email-data)) err-already-classified)
    
    ;; Update email data
    (map-set tracked-emails
      { email-id: email-id }
      (merge email-data {
        response-received: true,
        response-time: (some response-time),
        in-blackhole: false
      })
    )
    
    ;; Update patterns
    (update-sender-on-response (get sender email-data) response-time)
    (update-recipient-on-response (get recipient email-data) response-time)
    
    ;; Update accuracy metrics
    (var-set total-predictions (+ (var-get total-predictions) u1))
    (if (< (get prediction-score email-data) medium-risk-threshold)
      (var-set accurate-predictions (+ (var-get accurate-predictions) u1))
      true
    )
    
    (ok true)
  )
)

(define-public (mark-as-blackhole (email-id uint))
  (let (
    (email-data (unwrap! (map-get? tracked-emails { email-id: email-id }) err-not-found))
  )
    ;; Verify caller is sender or contract owner
    (asserts! (or 
      (is-eq tx-sender (get sender email-data))
      (is-eq tx-sender contract-owner)
    ) err-unauthorized)
    
    ;; Update to blackhole status
    (map-set tracked-emails
      { email-id: email-id }
      (merge email-data {
        in-blackhole: true,
        prediction-score: max-prediction-score,
        risk-level: "critical"
      })
    )
    
    ;; Update sender patterns
    (update-sender-on-blackhole (get sender email-data))
    
    ;; Update subject patterns
    (increment-subject-blackhole (get subject-hash email-data))
    
    ;; Update accuracy
    (var-set total-predictions (+ (var-get total-predictions) u1))
    (if (>= (get prediction-score email-data) high-risk-threshold)
      (var-set accurate-predictions (+ (var-get accurate-predictions) u1))
      true
    )
    
    (ok true)
  )
)

;; Private functions

(define-private (calculate-initial-prediction (sender principal) (recipient principal) (subject-hash (buff 32)))
  (let (
    (sender-reliability (get-sender-score sender))
    (recipient-responsiveness (get-recipient-score recipient))
    (subject-history (get-subject-score subject-hash))
  )
    ;; Weighted average: 40% sender, 40% recipient, 20% subject
    (/ (+ (* sender-reliability u40) 
          (* recipient-responsiveness u40)
          (* subject-history u20)) 
       u100)
  )
)

(define-private (get-sender-score (sender principal))
  (match (map-get? sender-patterns { sender: sender })
    patterns
      (let (
        (reliability (get reliability-score patterns))
      )
        (if (> reliability u0) reliability u50)
      )
    u50 ;; Default neutral score
  )
)

(define-private (get-recipient-score (recipient principal))
  (match (map-get? recipient-patterns { recipient: recipient })
    patterns
      (let (
        (responsiveness (get responsiveness-score patterns))
      )
        (if (> responsiveness u0) responsiveness u50)
      )
    u50 ;; Default neutral score
  )
)

(define-private (get-subject-score (subject-hash (buff 32)))
  (match (map-get? subject-patterns { subject-hash: subject-hash })
    patterns
      (get average-score patterns)
    u50 ;; Default neutral score
  )
)

(define-private (update-sender-pattern-on-register (sender principal))
  (match (map-get? sender-patterns { sender: sender })
    patterns
      (map-set sender-patterns
        { sender: sender }
        (merge patterns {
          total-emails-sent: (+ (get total-emails-sent patterns) u1)
        })
      )
    ;; Initialize if not exists
    (map-set sender-patterns
      { sender: sender }
      {
        total-emails-sent: u1,
        emails-ignored: u0,
        average-response-time: u0,
        reliability-score: u50
      }
    )
  )
)

(define-private (update-recipient-pattern-on-register (recipient principal))
  (match (map-get? recipient-patterns { recipient: recipient })
    patterns
      (map-set recipient-patterns
        { recipient: recipient }
        (merge patterns {
          total-emails-received: (+ (get total-emails-received patterns) u1)
        })
      )
    ;; Initialize if not exists
    (map-set recipient-patterns
      { recipient: recipient }
      {
        total-emails-received: u1,
        emails-responded: u0,
        emails-deferred: u0,
        average-deferral-count: u0,
        responsiveness-score: u50
      }
    )
  )
)

(define-private (update-subject-pattern (subject-hash (buff 32)) (score uint))
  (match (map-get? subject-patterns { subject-hash: subject-hash })
    patterns
      (let (
        (new-count (+ (get occurrence-count patterns) u1))
        (total-score (+ (* (get average-score patterns) (get occurrence-count patterns)) score))
      )
        (map-set subject-patterns
          { subject-hash: subject-hash }
          (merge patterns {
            occurrence-count: new-count,
            average-score: (/ total-score new-count)
          })
        )
      )
    ;; Initialize if not exists
    (map-set subject-patterns
      { subject-hash: subject-hash }
      {
        occurrence-count: u1,
        blackhole-count: u0,
        average-score: score
      }
    )
  )
)

(define-private (update-recipient-on-deferral (recipient principal))
  (match (map-get? recipient-patterns { recipient: recipient })
    patterns
      (let (
        (new-deferred (+ (get emails-deferred patterns) u1))
        (total-received (get total-emails-received patterns))
        (new-responsiveness (if (> total-received u0)
                              (- u100 (/ (* new-deferred u100) total-received))
                              u50))
      )
        (map-set recipient-patterns
          { recipient: recipient }
          (merge patterns {
            emails-deferred: new-deferred,
            responsiveness-score: new-responsiveness
          })
        )
      )
    true
  )
)

(define-private (update-sender-on-response (sender principal) (response-time uint))
  (match (map-get? sender-patterns { sender: sender })
    patterns
      (map-set sender-patterns
        { sender: sender }
        (merge patterns {
          average-response-time: response-time
        })
      )
    true
  )
)

(define-private (update-recipient-on-response (recipient principal) (response-time uint))
  (match (map-get? recipient-patterns { recipient: recipient })
    patterns
      (let (
        (new-responded (+ (get emails-responded patterns) u1))
        (total-received (get total-emails-received patterns))
        (new-responsiveness (if (> total-received u0)
                              (/ (* new-responded u100) total-received)
                              u50))
      )
        (map-set recipient-patterns
          { recipient: recipient }
          (merge patterns {
            emails-responded: new-responded,
            responsiveness-score: new-responsiveness
          })
        )
      )
    true
  )
)

(define-private (update-sender-on-blackhole (sender principal))
  (match (map-get? sender-patterns { sender: sender })
    patterns
      (let (
        (new-ignored (+ (get emails-ignored patterns) u1))
        (total-sent (get total-emails-sent patterns))
        (new-reliability (if (> total-sent u0)
                           (- u100 (/ (* new-ignored u100) total-sent))
                           u50))
      )
        (map-set sender-patterns
          { sender: sender }
          (merge patterns {
            emails-ignored: new-ignored,
            reliability-score: new-reliability
          })
        )
      )
    true
  )
)

(define-private (increment-subject-blackhole (subject-hash (buff 32)))
  (match (map-get? subject-patterns { subject-hash: subject-hash })
    patterns
      (map-set subject-patterns
        { subject-hash: subject-hash }
        (merge patterns {
          blackhole-count: (+ (get blackhole-count patterns) u1)
        })
      )
    true
  )
)

(define-private (get-update-count (email-id uint))
  (let (
    (result (fold check-update-exists (list u0 u1 u2 u3 u4 u5 u6 u7 u8 u9) { email-id: email-id, count: u0 }))
  )
    ;; Return count from fold result
    (get count result)
  )
)

(define-private (check-update-exists (update-num uint) (context { email-id: uint, count: uint }))
  (match (map-get? prediction-log { email-id: (get email-id context), update-count: update-num })
    log-entry
      { email-id: (get email-id context), count: update-num }
    context
  )
)

(define-private (get-count-result (result { email-id: uint, count: uint }))
  (get count result)
)

;; title: reply-later-blackhole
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

