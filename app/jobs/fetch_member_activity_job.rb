class FetchMemberActivityJob < FactionApiJob
  queue_with_priority 10
  limits_concurrency to: 1, key: FACTION_KEY_LOOKUP, group: CONCURRENCY_GROUP

  retry_on ActiveRecord::StatementTimeout, wait: 10.seconds, attempts: 3

  def perform(faction_id)
    faction = Faction.find_by(id: faction_id)
    return unless faction

    api_key = faction.torn_api_key&.key
    return unless api_key

    members = TornApi::Faction::Members.new(api_key, faction.torn_id).fetch
    now = Time.current

    snapshots = members.map do |member|
      status = if member.last_action_status.in?(%w[Online Idle])
                 member.last_action_status
      elsif member.last_action_timestamp && (now.to_i - member.last_action_timestamp) < 900
                 "Online"
      else
                 "Offline"
      end

      {
        faction_id: faction.id,
        torn_member_id: member.id,
        member_name: member.name,
        recorded_at: now,
        hour_utc: now.hour,
        day_of_week: now.wday,
        status: status,
        created_at: now,
        updated_at: now
      }
    end

    MemberActivitySnapshot.insert_all(snapshots) if snapshots.any?
  rescue TornApi::InvalidKeyError => e
    Rails.logger.error("FetchMemberActivityJob: Invalid API key for faction #{faction_id}: #{e.message}")
  rescue TornApi::ApiError => e
    Rails.logger.error("FetchMemberActivityJob: Failed for faction #{faction_id}: #{e.message}")
  end
end
