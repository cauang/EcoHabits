defmodule EcohabitsWeb.HabitoLive.Index do
  use EcohabitsWeb, :live_view

  alias Ecohabits.Habitos
  alias Ecohabits.Habitos.Habito

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:active_nav, "habitos")
     |> assign(:filtro_categoria, "all")
     |> assign(:busca, "")
     |> assign(:habito_excluir, nil)
     |> assign(:categorias, Habitos.list_categorias())
     |> carregar_habitos()}
  end

  @impl true
  def handle_params(params, _url, socket) do
    {:noreply, apply_action(socket, socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :new, _params) do
    socket
    |> assign(:page_title, "Novo Hábito")
    |> assign_habito(%Habito{})
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    socket
    |> assign(:page_title, "Editar Hábito")
    |> assign_habito(Habitos.get_habito!(socket.assigns.current_scope, id))
  end

  defp apply_action(socket, :index, _params) do
    socket
    |> assign(:page_title, "Meus Hábitos")
    |> assign_habito(%Habito{})
  end

  defp assign_habito(socket, habito) do
    socket
    |> assign(:habito, habito)
    |> assign(:form, to_form(Habitos.change_habito(habito)))
  end

  @impl true
  def handle_event("filtrar_categoria", %{"id" => id}, socket) do
    {:noreply, socket |> assign(:filtro_categoria, id) |> carregar_habitos()}
  end

  def handle_event("buscar", %{"busca" => busca}, socket) do
    {:noreply, socket |> assign(:busca, busca) |> carregar_habitos()}
  end

  def handle_event("checkin", %{"id" => id}, socket) do
    case Habitos.fazer_checkin(socket.assigns.current_scope, id) do
      {:ok, _registro} ->
        {:noreply,
         socket |> put_flash(:info, "Check-in realizado com sucesso!") |> carregar_habitos()}

      {:error, :not_found} ->
        {:noreply, habito_nao_encontrado(socket)}

      {:error, %Ecto.Changeset{errors: errors}} ->
        mensagem = Enum.map_join(errors, " ", fn {_campo, erro} -> translate_error(erro) end)
        {:noreply, socket |> put_flash(:error, mensagem) |> carregar_habitos()}
    end
  end

  def handle_event("save", %{"habito" => params}, socket) do
    case salvar_habito(socket, socket.assigns.live_action, params) do
      {:ok, mensagem} ->
        {:noreply,
         socket
         |> put_flash(:info, mensagem)
         |> carregar_habitos()
         |> push_patch(to: ~p"/habitos")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, :form, to_form(changeset))}
    end
  end

  def handle_event("confirmar_exclusao", %{"id" => id}, socket) do
    case Habitos.get_habito(socket.assigns.current_scope, id) do
      nil -> {:noreply, habito_nao_encontrado(socket)}
      habito -> {:noreply, assign(socket, :habito_excluir, habito)}
    end
  end

  def handle_event("cancelar_exclusao", _params, socket) do
    {:noreply, assign(socket, :habito_excluir, nil)}
  end

  def handle_event("deletar", _params, %{assigns: %{habito_excluir: nil}} = socket) do
    {:noreply, socket}
  end

  def handle_event("deletar", _params, socket) do
    habito = socket.assigns.habito_excluir
    socket = assign(socket, :habito_excluir, nil)

    case Habitos.delete_habito(socket.assigns.current_scope, habito) do
      {:ok, _habito} ->
        {:noreply,
         socket
         |> put_flash(:info, "Hábito \"#{habito.nome}\" excluído com sucesso.")
         |> carregar_habitos()}

      {:error, _changeset} ->
        {:noreply, habito_nao_encontrado(socket)}
    end
  end

  defp salvar_habito(socket, :edit, params) do
    %{current_scope: scope, habito: habito} = socket.assigns

    with {:ok, _habito} <- Habitos.update_habito(scope, habito, params) do
      {:ok, "Hábito atualizado com sucesso."}
    end
  end

  defp salvar_habito(socket, _action, params) do
    with {:ok, _habito} <- Habitos.create_habito(socket.assigns.current_scope, params) do
      {:ok, "Hábito criado com sucesso."}
    end
  end

  defp habito_nao_encontrado(socket) do
    socket |> put_flash(:error, "Hábito não encontrado.") |> carregar_habitos()
  end

  defp carregar_habitos(socket) do
    %{current_scope: scope, filtro_categoria: categoria_id, busca: busca} = socket.assigns
    user = %{scope.user | points: Habitos.total_points(scope.user.id)}

    socket
    |> assign(:current_scope, %{scope | user: user})
    |> assign(:pontuacao_semanal, Habitos.obter_pontuacao_semanal(user.id))
    |> assign(:habitos_checados_hoje, Habitos.list_habitos_checados_hoje(user.id))
    |> assign(:habitos, Habitos.list_habitos(scope, %{categoria_id: categoria_id, busca: busca}))
  end

  defp border_gradient_categoria("Alimentação"), do: "from-orange-400 to-orange-500"
  defp border_gradient_categoria("Transporte"), do: "from-blue-400 to-blue-500"
  defp border_gradient_categoria("Energia"), do: "from-yellow-400 to-yellow-500"
  defp border_gradient_categoria("Água"), do: "from-cyan-400 to-cyan-500"
  defp border_gradient_categoria("Resíduos"), do: "from-emerald-400 to-emerald-500"
  defp border_gradient_categoria(_), do: "from-green-400 to-green-500"

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app
      flash={@flash}
      current_scope={@current_scope}
      pontuacao_semanal={@pontuacao_semanal}
      active_nav={@active_nav}
    >
      <div class="space-y-6">
        <div class="flex items-center justify-between">
          <div>
            <h1 class="text-3xl text-gray-800">Meus Hábitos</h1>
            <p class="text-gray-600 mt-1">Gerencie e pratique seus hábitos sustentáveis</p>
          </div>
          <.link
            patch={~p"/habitos/novo"}
            class="flex items-center gap-2 bg-gradient-to-r from-emerald-500 to-teal-600 text-white px-6 py-3 rounded-lg hover:from-emerald-600 hover:to-teal-700 transition-all shadow-md hover:shadow-lg"
          >
            <.icon name="hero-plus-solid" class="w-5 h-5" /> Novo Hábito
          </.link>
        </div>

        <div class="bg-white rounded-2xl shadow-lg p-6">
          <form
            id="busca-form"
            phx-change="buscar"
            class="flex items-center gap-4 mb-4"
            onsubmit="return false;"
          >
            <.icon name="hero-magnifying-glass" class="w-5 h-5 text-gray-400" />
            <input
              type="text"
              id="busca-input"
              name="busca"
              value={@busca}
              phx-debounce="300"
              placeholder="Buscar hábitos..."
              class="flex-1 outline-none text-gray-700 bg-transparent"
            />
          </form>

          <div class="flex items-center gap-3 overflow-x-auto pb-2">
            <button
              phx-click="filtrar_categoria"
              phx-value-id="all"
              class={[
                "flex items-center gap-2 px-4 py-2 rounded-lg whitespace-nowrap transition-all",
                @filtro_categoria == "all" && "bg-emerald-100 text-emerald-700 shadow-sm",
                @filtro_categoria != "all" && "bg-gray-100 text-gray-600 hover:bg-gray-200"
              ]}
            >
              <.icon name="hero-funnel" class="w-4 h-4" /> Todos
            </button>
            <button
              :for={categoria <- @categorias}
              id={"filtro-categoria-#{categoria.id}"}
              phx-click="filtrar_categoria"
              phx-value-id={categoria.id}
              class={[
                "flex items-center gap-2 px-4 py-2 rounded-lg whitespace-nowrap transition-all",
                @filtro_categoria == to_string(categoria.id) &&
                  "bg-emerald-100 text-emerald-700 shadow-sm",
                @filtro_categoria != to_string(categoria.id) &&
                  "bg-gray-100 text-gray-600 hover:bg-gray-200"
              ]}
            >
              <.icon name={category_icon(categoria.nome)} class="w-4 h-4" /> {categoria.nome}
            </button>
          </div>
        </div>

        <div class="grid md:grid-cols-2 lg:grid-cols-3 gap-6">
          <%= for habito <- @habitos do %>
            <div
              id={"habito-#{habito.id}"}
              class={[
                "bg-white rounded-2xl shadow-lg overflow-hidden hover:shadow-xl transition-shadow",
                habito.id in @habitos_checados_hoje && "ring-2 ring-emerald-400"
              ]}
            >
              <div class={[
                "h-2 bg-gradient-to-r",
                border_gradient_categoria(habito.categoria.nome)
              ]}>
              </div>
              <div class="p-6">
                <div class="flex items-start justify-between mb-3">
                  <h3 class="text-lg text-gray-800 flex-1">{habito.nome}</h3>
                  <div class="flex items-center gap-1">
                    <.link
                      patch={~p"/habitos/#{habito.id}/editar"}
                      id={"editar-#{habito.id}"}
                      class="p-2 hover:bg-gray-100 rounded-lg transition-colors"
                    >
                      <.icon name="hero-pencil" class="w-4 h-4 text-gray-500" />
                    </.link>
                    <button
                      id={"deletar-#{habito.id}"}
                      phx-click="confirmar_exclusao"
                      phx-value-id={habito.id}
                      class="p-2 hover:bg-red-50 rounded-lg transition-colors"
                    >
                      <.icon name="hero-trash" class="w-4 h-4 text-red-500" />
                    </button>
                  </div>
                </div>

                <p class="text-sm text-gray-600 mb-4">{habito.descricao}</p>
                <div class="flex items-center gap-2 mb-4">
                  <span class="text-xs bg-gray-100 text-gray-600 px-3 py-1 rounded-full">
                    {habito.categoria.nome}
                  </span>
                  <div class="flex items-center gap-1 text-emerald-600">
                    <.icon name="hero-trophy" class="w-4 h-4" />
                    <span class="text-sm">+{habito.pontuacao} pts</span>
                  </div>
                </div>

                <%= if habito.id in @habitos_checados_hoje do %>
                  <div
                    id={"realizado-#{habito.id}"}
                    class="w-full py-3 rounded-lg bg-emerald-100 text-emerald-700 text-center font-semibold"
                  >
                    <.icon name="hero-check" class="w-5 h-5 inline-block mr-2" /> Realizado Hoje
                  </div>
                <% else %>
                  <button
                    id={"checkin-#{habito.id}"}
                    phx-click="checkin"
                    phx-value-id={habito.id}
                    class="w-full py-3 rounded-lg transition-all bg-gradient-to-r from-emerald-500 to-teal-600 text-white hover:from-emerald-600 hover:to-teal-700 shadow-md hover:shadow-lg"
                  >
                    Fazer check-in
                  </button>
                <% end %>
              </div>
            </div>
          <% end %>
        </div>

        <%!-- Modal de criação / edição --%>
        <div
          :if={@live_action in [:new, :edit]}
          class="fixed inset-0 z-50 flex items-center justify-center overflow-y-auto overflow-x-hidden bg-black/50 p-4"
          id="habit-modal"
        >
          <div class="bg-white rounded-2xl shadow-2xl max-w-md w-full p-8 relative z-10">
            <h2 class="text-2xl text-gray-800 mb-6">
              {if @live_action == :edit, do: "Editar Hábito", else: "Novo Hábito Sustentável"}
            </h2>

            <%= if Enum.any?(@form.errors) do %>
              <div class="rounded-xl border border-red-200 bg-red-50 p-4 text-sm text-red-700 mb-4">
                <div class="font-semibold mb-2">Corrija os erros abaixo:</div>
                <ul class="list-disc list-inside space-y-1">
                  <%= for {field, {message, opts}} <- @form.errors do %>
                    <li>
                      <strong>{Phoenix.Naming.humanize(field)}:</strong> {translate_error(
                        {message, opts}
                      )}
                    </li>
                  <% end %>
                </ul>
              </div>
            <% end %>

            <.form
              for={@form}
              id="habito-form"
              phx-submit="save"
              action={~p"/habitos/novo"}
              method="post"
              class="space-y-4"
            >
              <div>
                <label class="block text-sm text-gray-700 mb-2">Nome do hábito</label>
                <.input
                  field={@form[:nome]}
                  type="text"
                  placeholder="Ex: Separar lixo reciclável"
                  class="w-full px-4 py-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-emerald-500 text-gray-800"
                />
              </div>

              <div>
                <label class="block text-sm text-gray-700 mb-2">Descrição</label>
                <.input
                  field={@form[:descricao]}
                  type="textarea"
                  placeholder="Descreva o hábito..."
                  rows="3"
                  class="w-full px-4 py-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-emerald-500 text-gray-800"
                />
              </div>

              <div>
                <label class="block text-sm text-gray-700 mb-2">Categoria</label>
                <.input
                  field={@form[:categoria_id]}
                  type="select"
                  options={Enum.map(@categorias, &{&1.nome, &1.id})}
                  class="w-full px-4 py-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-emerald-500 text-gray-800"
                />
              </div>

              <div>
                <label class="block text-sm text-gray-700 mb-2">Pontuação</label>
                <.input
                  field={@form[:pontuacao]}
                  type="number"
                  placeholder="10"
                  class="w-full px-4 py-3 border border-gray-300 rounded-lg focus:outline-none focus:ring-2 focus:ring-emerald-500 text-gray-800"
                />
              </div>

              <div class="flex gap-3 mt-6">
                <.link
                  patch={~p"/habitos"}
                  class="flex-1 px-6 py-3 border border-gray-300 text-gray-700 rounded-lg hover:bg-gray-50 transition-colors text-center"
                >
                  Cancelar
                </.link>
                <button
                  type="submit"
                  id="habito-submit"
                  class="flex-1 px-6 py-3 bg-gradient-to-r from-emerald-500 to-teal-600 text-white rounded-lg hover:from-emerald-600 hover:to-teal-700 transition-all shadow-md"
                >
                  {if @live_action == :edit, do: "Salvar alterações", else: "Criar Hábito"}
                </button>
              </div>
            </.form>
          </div>
          <div
            class="absolute inset-0 transition-opacity bg-black/50"
            aria-hidden="true"
            phx-click={JS.patch(~p"/habitos")}
          >
          </div>
        </div>

        <%!-- Modal de Exclusão --%>
        <div
          :if={@habito_excluir}
          class="fixed inset-0 z-50 flex items-center justify-center overflow-y-auto overflow-x-hidden bg-black/50 p-4"
          id="delete-modal"
        >
          <div class="bg-white rounded-2xl shadow-2xl max-w-sm w-full p-8 relative z-10 text-center">
            <div class="mx-auto flex items-center justify-center h-16 w-16 rounded-full bg-red-100 mb-6">
              <.icon name="hero-exclamation-triangle" class="h-8 w-8 text-red-600" />
            </div>
            <h2 class="text-2xl text-gray-800 mb-2 font-semibold">Excluir Hábito?</h2>
            <p class="text-gray-600 mb-8">
              Tem certeza que deseja excluir permanentemente o hábito <strong>{ @habito_excluir.nome }</strong>?<br />
              Essa ação não pode ser desfeita e os check-ins serão perdidos.
            </p>

            <div class="flex gap-3">
              <button
                phx-click="cancelar_exclusao"
                class="flex-1 px-6 py-3 border border-gray-300 text-gray-700 font-medium rounded-lg hover:bg-gray-50 transition-colors"
              >
                Cancelar
              </button>
              <button
                id="confirmar-exclusao"
                phx-click="deletar"
                class="flex-1 px-6 py-3 bg-red-600 text-white font-medium rounded-lg hover:bg-red-700 transition-all shadow-md"
              >
                Sim, excluir
              </button>
            </div>
          </div>
          <div
            class="absolute inset-0 transition-opacity bg-black/50"
            aria-hidden="true"
            phx-click="cancelar_exclusao"
          >
          </div>
        </div>
      </div>
    </Layouts.app>
    """
  end
end
