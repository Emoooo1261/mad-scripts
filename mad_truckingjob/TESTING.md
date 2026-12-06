# Trucking Job Manual Test Strategy

Use a staging server and test characters. This checklist follows the delivery/return flow, payouts, and saved-job recovery.

## Before testing

- Ensure `mad_truckingjob`, `ox_lib`, `ox_target`, `ox_inventory`, `oxmysql`, `qbx_core`, and `qbx_vehiclekeys` are running.
- Use a character with a known bank balance. Record the balance before each payout test.
- Keep the three configured truck/trailer spawn pairs clear, except when deliberately testing blocked spawns.
- Have a second player available for isolation tests.
- For each job, record the starting boss, selected contract, destination, vehicle models, bank balance, and result. Check server logs for errors; where practical, confirm the matching row in `mad_truckingjob_contracts` changes from `active` to the expected terminal status.
- Clean up/cancel the active job between scenarios unless a step explicitly continues the same contract.

## Base: one delivery, normal condition
1. Go to City Docks and target the Boss. Verify the menu offers every other contract (Paleto and Sandy, not City Docks).
2. Select contract.
Verify
    - 1 truck and 1 trailer spawn in matching pair.
    - Player receives keys to the truck.
    - Truck, trailer and delivery destination blips appear.
        - Truck and trailer blips don't dissapear when you leave stream distance (if not streamed in, the blips are showing last known location).
        - Truck blip is intentionally hidden while player is driving the truck and it's showing again when player exits the truck.
3. Verify no second contract can be started (simultaneously) from the same and the other bosses.
4. Get the truck and trailer to the drop off destination. Verify the route leads to the delivery point.
5. At the destination, interact with the trailer.
Verify
    - Option **Return Trailer** shows up only when in range (15 meters from drop off point).
    - Option **Return Truck** only shows up after selecting to **Return Trailer**.
6. Select **Return Trailer**
Verify
    - The trailer despawns.
    - The trailer blip disappears.
    - Contract remains active (interacting with the Boss shows currently active job and option to cancel).
    - Option **Return Truck** now shows up when interacting with the truck.
        - Verify this option is only available when in range (15 meters from drop off point).
7. Go to the destination boss and select **Return truck and finish job**
Verify
    - The truck despawns.
    - The truck and the drop off blips disappear.
    - Keys are removed.
    - The job is no longer active.
    - The bank balance of the player increases by the job reward.
8. Interact with a boss again and verify the starting new-job menu is available.
9. Repeat for each different Boss (job start). Verify that each boss can both start and receive a delivery.

## Delivery chaining and truck return

1. Start a delivery and return its trailer normally.
2. At the destination boss, select a different available contract.
Verify
    - A new trailer spawns.
    - The same truck is retained.
    - The destination and trailer blips update.
3. Attempt to select the next delivery before returning the current trailer. Verify it is unavailable.
4. Return the second trailer, then finish the job at the boss.
Verify
    - One payout covers the (2) accumulated deliveries
    - The second delivery increases the final reward by the configured 5% completion bonus per completed delivery, in addition to adding its route reward.
    - The contract is completed (can start a new job).
5. Repeat, but after returning the trailer, use the truck’s **Return Truck** target at the delivery point instead of the boss menu. Verify the same final cleanup and payout.

## Rejection and spawn handling

1. Stand away from every boss and try to interact with a boss/start a contract. Verify the interaction is unavailable.
2. Start a job, then try **Cancel active job** while far from all bosses. Verify cancellation is refused and the contract/vehicles remain active.
3. Clear any active job. Put vehicles across all spawn pairs at a boss, then attempt to start a delivery there. Verify a clear error, no active contract, and no partial truck/trailer spawn.
4. Move vehicles away from one matching pair and retry. Confirm the job starts in that pair.
5. Where possible, block only one member of a pair and verify the script does not use the other member of that blocked pair.

## Cancellation and money outcomes

1. Start a job and cancel it at a boss before completing any delivery. Confirm the contract is cancelled, vehicles/targets are cleaned up when nearby, and no payout is given.
2. Start another job, complete one trailer delivery, then cancel at a boss. Confirm cancellation pays half of the accumulated reward, the contract becomes cancelled, and the remaining job vehicles are cleaned up when nearby.
3. Repeat cancellation with the truck away from drop off destionation and player (100m). Verify it remains in the world, but is no longer usable as an active job vehicle. Verify the job is cleared.

## Vehicle condition and payout rules

Do these on separate jobs so damage does not affect another result. The code treats engine or body health below 300 as broken. Broken trailer halves the current delivery reward, while a broken truck halves the whole accumulated reward (does stack). The reward is accumulated with a 5% completion bonus for each completed delivery.

1. Damage the trailer below the threshold before returning it. Confirm the delivery still completes and that delivery’s reward contribution is halved.
2. Complete a delivery with the trailer intact, then damage the truck below the threshold before finishing the job. Confirm the accumulated job reward is halved before the delivery-count bonus is applied.
3. Complete two deliveries, damage both the second trailer and the truck, then finish. Confirm only the damaged trailer’s current delivery contribution is halved, then the remaining accumulated reward is halved for the damaged truck, and the completion bonus is applied.
4. In all cases, compare the bank balance change with the final `reward` stored for that contract.

## Restart, reconnect, and multiple players

1. Start a job and disconnect/reconnect before returning the trailer. Confirm the contract, destination, truck, trailer, targets, blips, and truck keys are restored.
2. Start another job, return its trailer, then disconnect/reconnect while only the truck remains. Confirm the active job restores with no trailer and can still be finished at the destination boss.
3. With an active job, restart the `mad_truckingjob` resource. Confirm the job state and vehicles recover and that boss peds/blips/targets are not duplicated.
4. With an active job, restart the server. Confirm the active contract and vehicle positions recover, the remaining time is preserved, and the job can be completed.
5. Have two players start separate jobs. Confirm each sees/owns only their own job vehicles, cannot return the other player’s vehicles, and can complete independently.

## Expiration

The initial contract timeout is 45 minutes. After the initial start, the timeout increases with 20 minutes for each new delivery started. If at least 1 trailer has been delivered for the current job, but the job expires, that is treated the same as returning a broken truck, so total reward is halved and still payed out.

1. Start a job and let it expire without completing a delivery. Confirm the contract ends, the player receives no payout, the client clears the job and shows an expiry notification, and job vehicles/keys are cleaned up.
2. Start another job, complete at least one trailer delivery, then let the remaining contract time expire. Confirm the expiry payout is half the remaining accumulated reward and the contract ends.
3. For a restart/reconnect case, start a job, reconnect or restart the resource, and let it expire. Confirm it expires only once and does not pay twice.
