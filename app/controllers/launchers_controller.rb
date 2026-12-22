class LaunchersController < ApplicationController
  def show
    @apps = App.added.visible.ordered.with_units
  end
end
