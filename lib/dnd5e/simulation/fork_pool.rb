# frozen_string_literal: true

require 'json'

module Dnd5e
  module Simulation
    # Runs a block in forked worker processes and collects each return value.
    # Return values cross a pipe as JSON, so they come back with string keys.
    module ForkPool
      class WorkerError < StandardError; end

      def self.available?
        Process.respond_to?(:fork)
      end

      # @param jobs [Array] one entry per worker, passed to the block.
      # @return [Array] the block results, in job order.
      def self.map(jobs, &)
        $stdout.flush
        $stderr.flush
        workers = []
        jobs.each { |job| workers << spawn_worker(job, workers.map(&:last), &) }
        workers.map { |pid, reader| collect(pid, reader) }
      end

      def self.spawn_worker(job, inherited, &)
        reader, writer = IO.pipe
        pid = fork do
          [reader, *inherited].each(&:close)
          work(job, writer, &)
        end
        writer.close
        [pid, reader]
      end

      # exit! skips at_exit hooks (Minitest, Sinatra, SimpleCov) inherited from the parent.
      def self.work(job, writer)
        writer.write(JSON.generate(['ok', yield(job)]))
      rescue StandardError => e
        writer.write(JSON.generate(['error', "#{e.class}: #{e.message}\n#{e.backtrace&.join("\n")}"]))
      ensure
        writer.close
        $stdout.flush
        exit!(0)
      end

      def self.collect(pid, reader)
        data = reader.read
        reader.close
        Process.wait(pid)
        raise WorkerError, "Worker #{pid} exited without a result" if data.empty?

        status, value = JSON.parse(data)
        raise WorkerError, value if status == 'error'

        value
      end

      private_class_method :spawn_worker, :work, :collect
    end
  end
end
