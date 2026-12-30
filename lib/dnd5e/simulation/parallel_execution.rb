# frozen_string_literal: true

require 'etc'
require_relative 'fork_pool'

module Dnd5e
  module Simulation
    # Splits a Runner's battles across worker processes.
    #
    # A result handler opts in by implementing reset_tally, export_tally and
    # merge_tally. Other handlers keep running serially.
    module ParallelExecution
      # Below this many battles, forking is not worth it.
      MIN_PARALLEL_BATTLES = 50

      private

      def parallel?(count)
        @workers > 1 && count >= MIN_PARALLEL_BATTLES &&
          ForkPool.available? && @result_handler.respond_to?(:merge_tally)
      end

      def default_workers
        Integer(ENV.fetch('DND5E_WORKERS', Etc.nprocessors))
      end

      def run_parallel(count)
        tallies = ForkPool.map(worker_jobs(count)) { |share, seed| run_share(share, seed) }
        tallies.each { |tally| merge_share(tally) }
      end

      # Seeds come from the parent's generator, so srand still reproduces a run
      # for a given worker count.
      def worker_jobs(count)
        base, extra = count.divmod(@workers)
        Array.new(@workers) { |i| [base + (i < extra ? 1 : 0), Random.rand(2**62)] }
      end

      def run_share(share, seed)
        srand(seed)
        @result_handler.reset_tally
        share.times { run_battle }
        @result_handler.export_tally
      end

      def merge_share(tally)
        before = handler_results.size
        @result_handler.merge_tally(tally, @scenario.teams)
        @results.concat(handler_results.drop(before))
      end

      def handler_results
        @result_handler.respond_to?(:results) ? @result_handler.results : []
      end
    end
  end
end
