# frozen_string_literal: true

# @api private
# @since 1.9.0
class RedisQueuedLocks::Swarm::ProbeHosts < RedisQueuedLocks::Swarm::SwarmElement::Threaded
  class << self
    # Probes all hosts (threads) of the current process with one command (one round trip per probe,
    # one probe time for all hosts).
    # Returns a list of living hosts as a element command result. Result example:
    # {
    #   ok: <Boolean>,
    #   result: {
    #     host_id1 <String> => score1 <Float>,
    #     host_id2 <String> => score2 <Float>,
    #     etc...
    #   }
    # }
    #
    # @param redis_client [RedisClient]
    # @param uniq_identity [String]
    # @return [::Hash]
    #
    # @api private
    # @since 1.9.0
    # @version 2.2.0
    def probe_hosts(redis_client, uniq_identity)
      possible_hosts = RedisQueuedLocks::Resource.possible_host_identifiers(uniq_identity)
      probe_score = Time.now.to_f
      probed_hosts = possible_hosts.to_h { |host_id| [host_id, probe_score] }

      redis_client.call('HSET', RedisQueuedLocks::Resource::SWARM_KEY, probed_hosts)

      { ok: true, result: probed_hosts }
    end
  end

  # @return [Boolean]
  #
  # @api private
  # @since 1.9.0
  def enabled?
    rql_client.config['swarm.probe_hosts.enabled_for_swarm']
  end

  # @return [Thread]
  #
  # @api private
  # @since 1.9.0
  def spawn_main_loop!
    Thread.new do
      redis_client = RedisQueuedLocks::Swarm::RedisClientBuilder.build(
        pooled: rql_client.config['swarm.probe_hosts.redis_config.pooled'],
        sentinel: rql_client.config['swarm.probe_hosts.redis_config.sentinel'],
        config: rql_client.config['swarm.probe_hosts.redis_config.config'],
        pool_config: rql_client.config['swarm.probe_hosts.redis_config.pool_config']
      )

      loop do
        RedisQueuedLocks::Swarm::ProbeHosts.probe_hosts(redis_client, rql_client.uniq_identity)
        sleep(rql_client.config['swarm.probe_hosts.probe_period'])
      end
    end
  end
end
