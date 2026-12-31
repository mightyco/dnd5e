# frozen_string_literal: true

require 'sinatra'
require 'json'
require 'fileutils'
require 'logger'

RubyVM::YJIT.enable if defined?(RubyVM::YJIT.enable)
require_relative '../lib/dnd5e/simulation/metadata'
require_relative '../lib/dnd5e/simulation/payload_runner'

# Configuration
UI_DIST_DIR = File.expand_path('../ui/dist', __dir__)
PRESETS_DIR = File.expand_path('../data/simulations/presets', __dir__)
CUSTOM_DIR = File.expand_path('../data/simulations/custom', __dir__)
SIMULATION_ID = /\A[\w-]{1,100}\z/ # Also a file name

set :public_folder, UI_DIST_DIR
set :port, 4567
set :bind, '127.0.0.1'

configure :test do
  set :protection, false
end

# Logging
log_dir = File.expand_path('../log', __dir__)
FileUtils.mkdir_p(log_dir)
logger = Logger.new(File.join(log_dir, 'api.log'))

# --- STATIC ASSETS ---

get '/' do
  send_file File.join(UI_DIST_DIR, 'index.html')
end

# Fallback for React Router / SPA
get %r{/(?!api|assets|favicon).*} do
  send_file File.join(UI_DIST_DIR, 'index.html')
end

get '/docs' do
  redirect '/docs/index.html'
end

get '/docs/*' do |path|
  docs_dir = File.expand_path('../docs/build', __dir__)
  file_path = File.join(docs_dir, path)
  file_path = File.join(file_path, 'index.html') if File.directory?(file_path)
  File.exist?(file_path) ? send_file(file_path) : halt(404, 'Docs Missing. Run rake unify:build')
end

# --- API ROUTES (Prefix Enforcement) ---

get '/api/health' do
  content_type :json
  { status: 'online', message: 'D&D 2024 Simulation API',
    ui_built: File.exist?(File.join(UI_DIST_DIR, 'index.html')) }.to_json
end

get '/api/metadata' do
  content_type :json
  Dnd5e::Simulation::Metadata.build.to_json
end

['/simulations', '/api/simulations'].each do |path|
  get path do
    content_type :json
    (list_simulations(PRESETS_DIR, 'preset') + list_simulations(CUSTOM_DIR, 'custom')).to_json
  end
end

['/simulations/:id', '/api/simulations/:id'].each do |path|
  get path do
    content_type :json
    sim = find_simulation(params[:id])
    halt 404, { error: 'Simulation not found' }.to_json unless sim
    sim.to_json
  end
end

['/simulations/run/:id', '/api/simulations/run/:id'].each do |path|
  post path do
    content_type :json
    sim = find_simulation(params[:id])
    halt 404, { error: 'Simulation not found' }.to_json unless sim
    run_sim_batch(sim)
  rescue StandardError => e
    halt 500, { error: e.message }.to_json
  end
end

['/run', '/api/run'].each do |path|
  post path do
    content_type :json
    run_sim_batch(JSON.parse(request.body.read))
  rescue StandardError => e
    logger.error "Simulation error: #{e.message}\n#{e.backtrace.join("\n")}"
    halt 500, { error: e.message }.to_json
  end
end

['/simulations/save', '/api/simulations/save'].each do |path|
  post path do
    content_type :json
    save_custom_sim(JSON.parse(request.body.read))
  rescue StandardError => e
    halt 500, { error: e.message }.to_json
  end
end

# --- HELPERS ---

def list_simulations(dir, type)
  return [] unless Dir.exist?(dir)

  Dir.glob("#{dir}/*.json").map do |path|
    map_simulation_file(path, type)
  end
end

def map_simulation_file(path, type)
  data = JSON.parse(File.read(path))
  {
    id: File.basename(path, '.json'),
    name: data['name'],
    description: data['description'],
    type: type,
    level: data['level'],
    num_simulations: data['num_simulations'],
    is_variable: !data['variables'].nil?
  }
end

def find_simulation(id)
  return unless SIMULATION_ID.match?(id)

  [PRESETS_DIR, CUSTOM_DIR].each do |dir|
    path = File.join(dir, "#{id}.json")
    return JSON.parse(File.read(path)) if File.exist?(path)
  end
  nil
end

def save_custom_sim(payload)
  raise ArgumentError, 'Invalid id' unless SIMULATION_ID.match?(payload['id'].to_s)

  FileUtils.mkdir_p(CUSTOM_DIR)
  path = File.join(CUSTOM_DIR, "#{payload['id']}.json")
  File.write(path, JSON.pretty_generate(payload))
  { status: 'success', path: path }.to_json
end

def run_sim_batch(preset)
  Dnd5e::Simulation::PayloadRunner.new.run(preset).to_json
end
