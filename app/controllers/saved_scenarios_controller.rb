class SavedScenariosController < ApplicationController
  include Pagy::Method
  include Filterable

  # Saved scenarios per page; other lists keep the Pagy default (10).
  PER_PAGE = 50
  # What each table row reads (owner, version), loaded once per page instead of once per row.
  ROW_PRELOADS = [ :version, { saved_scenario_users: :user } ].freeze

  # The Owner filter's values and the roles they stand for. A co-owner counts as owner.
  OWNER_ROLES = {
    "me" => [ User::Roles.index_of(:scenario_owner) ],
    "shared" => [ User::Roles.index_of(:scenario_viewer), User::Roles.index_of(:scenario_collaborator) ]
  }.freeze

  load_resource only: %i[discard undiscard publish unpublish confirm_destroy]
  load_and_authorize_resource only: %i[show edit update destroy]

  before_action :require_user, only: %i[index]
  before_action :welcome_back

  before_action only: %i[publish unpublish] do
    authorize!(:update, @saved_scenario)
  end

  before_action only: %i[discard undiscard confirm_destroy] do
    authorize!(:destroy, @saved_scenario)
  end

  # GET /saved_scenarios
  def index
    @pagy_saved_scenarios, @saved_scenarios = pagy(ordered_user_saved_scenarios, limit: PER_PAGE)
    load_column_filters
  end

  # Renders a partial of saved_scenarios based on turbo search and filters
  #
  # GET /saved_scenarios/list
  def list
    filtered = filter!(SavedScenario)
      .viewable_by?(current_user)
      .available
      .includes(*ROW_PRELOADS)
      .reorder(updated_at: :desc) # SavedScenario.filter sorts by creation date
    # viewable_by? joins the current user's own row, so this is their role on each scenario.
    if params[:owner].present?
      filtered = filtered.where(saved_scenario_users: { role_id: OWNER_ROLES.values_at(*params[:owner]).flatten.compact })
    end

    @pagy_saved_scenarios, @saved_scenarios = pagy(filtered, limit: PER_PAGE)
    load_column_filters

    render(
      partial: "saved_scenarios",
      locals: { saved_scenarios: @saved_scenarios, pagy_saved_scenarios: @pagy_saved_scenarios }
    )
  end

  # GET /saved_scenarios/1
  def show
  end

  # GET /saved_scenarios/1/edit
  def edit
  end

  # PATCH/PUT /saved_scenarios/1 or /saved_scenarios/1.json
  def update
    respond_to do |format|
      if @saved_scenario.update(saved_scenario_update_params)
        format.html {
 redirect_to @saved_scenario, notice: t("scenario.succesful_update") }
        format.json { render :show, status: :ok, location: @saved_scenario }
      else
        format.html { render :edit, status: :unprocessable_entity }
        format.json { render json: @saved_scenario.errors, status: :unprocessable_entity }
      end
    end
  end

  def confirm_destroy
    render :confirm_destroy, layout: "application"
  end

  # DELETE /saved_scenarios/1 or /saved_scenarios/1.json
  def destroy
    if SavedScenario::Purge.call(@saved_scenario, current_user).success?
      flash.notice = t("trash.deleted_flash")
    else
      flash.alert = t("trash.error")
    end

    redirect_to discarded_index_path
  end

  # Makes a scenario public.
  def publish
    @saved_scenario.update(private: false)

    ApiScenario::UpdatePrivacy.call_with_ids(
      engine_client(scenario: @saved_scenario),
      @saved_scenario.all_scenario_ids,
      private: false
    )

    redirect_to saved_scenario_path(@saved_scenario)
  end

  # Makes a scenario private.
  def unpublish
    @saved_scenario.update(private: true)

    ApiScenario::UpdatePrivacy.call_with_ids(
      engine_client(scenario: @saved_scenario),
      @saved_scenario.all_scenario_ids,
      private: true
    )

    redirect_to saved_scenario_path(@saved_scenario)
  end

  # Soft-deletes the scenario so that it no longer appears in listings.
  #
  # PUT /saved_scenarios/:id/discard
  def discard
    unless @saved_scenario.discarded?
      @saved_scenario.discarded_at = Time.zone.now
      @saved_scenario.save(touch: false)

      flash.notice = t("trash.discarded_flash")
      flash[:undo_params] = undiscard_saved_scenario_path(@saved_scenario)
    end

    redirect_back(fallback_location: saved_scenarios_path)
  end

  # Removes the soft-deletes of the scenario.
  #
  # PUT /saved_scenarios/:id/undiscard
  def undiscard
    unless @saved_scenario.kept?
      @saved_scenario.discarded_at = nil
      @saved_scenario.save(touch: false)

      flash.notice = t("trash.undiscarded_flash")
      flash[:undo_params] = discard_saved_scenario_path(@saved_scenario)
    end

    redirect_back(fallback_location: discarded_path)
  end

  private

  def user_saved_scenarios
    @user_saved_scenarios ||= current_user
      .saved_scenarios
      .available
      .includes(*ROW_PRELOADS)
  end

  def ordered_user_saved_scenarios
    user_saved_scenarios.order("updated_at DESC")
  end

  # Use callbacks to share common setup or constraints between actions.
  def set_saved_scenario
    @saved_scenario = SavedScenario.find(params[:id])
  end

  # The values the Area, Year, Version, Visibility and Owner column headers can filter on, and the values ticked in
  # this request. Each value lists all of the user's scenarios, so a ticked value never disappears;
  # its count follows the search and the other columns' filters, so it shows what a tick would add.
  def load_column_filters
    scenarios = current_user.saved_scenarios.available
    all = column_filter_combos(scenarios)
    matching = params[:search].present? ? column_filter_combos(scenarios.by_search(params[:search])) : all
    keys = %i[area_codes end_years version visibility owner]

    @selected_filters = keys.index_with { |key| Array(params[key]).map(&:to_s) }
    @selected_filters[:area_codes] = @selected_filters[:area_codes].map { |code| dutch_area(code) }

    totals, counts = keys.each_index.map do |i|
      narrowed = matching.select do |combo, _|
        keys.each_with_index.all? { |key, j| j == i || @selected_filters[key].empty? || @selected_filters[key].include?(combo[j]) }
      end
      [ tally_by(all, i), tally_by(narrowed, i) ]
    end.transpose

    option = ->(i, value, label) { { value:, label:, count: counts[i][value] } }
    @column_filters = {
      area_codes: totals[0].keys
        .sort_by { |code| [ -totals[0][code], t("areas.#{code}", default: code.upcase) ] }
        .map { |code| option.(0, code, t("areas.#{code}", default: code.upcase)) },
      end_years: totals[1].keys.sort_by(&:to_i).map { |year| option.(1, year, year) },
      # Latest first, then older versions newest first.
      version: Version.where(id: totals[2].keys)
        .sort_by { |version| [ version.default ? 0 : 1, -(version.released_on || Date.new).jd, -version.id ] }
        .map { |version| option.(2, version.id.to_s, version.label) },
      # Both values always, public first, so the panel reads the same for every user.
      visibility: %w[public private].map { |value| option.(3, value, t("scenario_bar.private.#{value == 'private'}")) },
      owner: OWNER_ROLES.keys.map { |value| option.(4, value, t("saved_scenarios.table.owned_by.#{value}")) }
    }
  end

  # How many scenarios have each [area, year, version, visibility, owner], as strings, in one query.
  def column_filter_combos(scenarios)
    scenarios.group(:area_code, :end_year, :version_id, :private, "saved_scenario_users.role_id").count
      .each_with_object(Hash.new(0)) do |((area, year, version, private, role), count), combos|
        owner = OWNER_ROLES.find { |_, roles| roles.include?(role) }&.first
        combos[[ dutch_area(area), year.to_s, version.to_s, private ? "private" : "public", owner ]] += count
      end
  end

  # The Dutch datasets filter as one area (see SavedScenario.filter), so they are counted as one.
  def dutch_area(code)
    SavedScenario::AREA_DUPS.include?(code) ? SavedScenario::AREA_DUPS.first : code
  end

  def tally_by(combos, index)
    combos.each_with_object(Hash.new(0)) { |(combo, count), tally| tally[combo[index]] += count }
  end

  # Only allow a list of trusted parameters through.
  def saved_scenario_update_params
    params.require(:saved_scenario).permit(
      :title, :description
    )
  end
end
