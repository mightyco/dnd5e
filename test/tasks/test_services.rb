# frozen_string_literal: true

require_relative '../test_helper'
require 'rake'
require 'tmpdir'
load File.expand_path('../../lib/tasks/services.rake', __dir__)

class TestServices < Minitest::Test
  def test_stop_process_terminates_the_whole_group
    Dir.mktmpdir do |dir|
      reader, writer = IO.pipe
      pid = spawn('sleep 30; true', pgroup: true, out: writer)
      writer.close
      stop(dir, pid)

      # EOF arrives only once the shell and its child have both exited.
      assert reader.wait_readable(5), 'process group is still running'
    ensure
      reader&.close
    end
  end

  private

  def stop(dir, pid)
    pid_file = File.join(dir, 'server.pid')
    File.write(pid_file, pid)
    Process.detach(pid)
    capture_io { ServiceHelpers.stop_process(pid_file, 'Test Server') }
  end
end
