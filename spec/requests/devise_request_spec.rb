require "rails_helper"

RSpec.describe "Devise authentication", type: :request do
  let(:user) { users(:root) }
  let(:password) { "Sudopwd123" }

  describe "sign in" do
    it "renders the sign in page" do
      get new_user_session_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('name="user[email]"')
      expect(response.body).to include('name="user[password]"')
      expect(response.body).to include('name="user[remember_me]"')
    end

    it "keeps the app's sign in wording" do
      get new_user_session_path
      expect(response.body).to include(">Sign in</h4>")
      expect(response.body).to include('value="Sign in"')
      expect(response.body).not_to include("Log in")
    end

    it "redirects anonymous users to sign in" do
      get orders_path
      expect(URI(response.location).path).to eq(new_user_session_path)
    end

    it "signs in with valid credentials" do
      post user_session_path, params: { user: { email: user.email, password: password } }
      expect(response).to redirect_to(root_path)
      follow_redirect!
      expect(controller.current_user).to eq(user)
    end

    it "sets a remember me cookie when requested" do
      post user_session_path, params: { user: { email: user.email, password: password, remember_me: "1" } }
      expect(response.cookies["remember_user_token"]).to be_present
    end

    it "does not sign in with an invalid password" do
      post user_session_path, params: { user: { email: user.email, password: "wrong-password" } }
      expect(response).not_to be_redirect
      expect(response.body).to match(/Invalid email or password\./i)
      expect(user.reload.failed_attempts).to eq(1)
    end

    it "does not sign in a locked user" do
      user.lock_access!(send_instructions: false)
      post user_session_path, params: { user: { email: user.email, password: password } }
      expect(response).not_to redirect_to(root_path)
    end

    it "signs out" do
      sign_in user
      delete destroy_user_session_path
      expect(response).to be_redirect
      get orders_path
      expect(URI(response.location).path).to eq(new_user_session_path)
    end
  end

  describe "password reset" do
    it "renders the forgot password page" do
      get new_user_password_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('name="user[email]"')
    end

    it "emails reset instructions" do
      expect do
        post user_password_path, params: { user: { email: user.email } }
      end.to change(ActionMailer::Base.deliveries, :size).by(1)

      expect(URI(response.location).path).to eq(new_user_session_path)
      mail = ActionMailer::Base.deliveries.last
      expect(mail.to).to eq([user.email])
      expect(mail.body.encoded).to match(%r{/users/password/edit\?[^"]*reset_password_token=})
    end

    it "resets the password with a valid token" do
      token = user.send_reset_password_instructions

      get edit_user_password_path(reset_password_token: token)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('name="user[password_confirmation]"')

      put user_password_path, params: { user: { reset_password_token: token,
                                                password: "NewPassword123",
                                                password_confirmation: "NewPassword123" } }
      expect(response).to be_redirect
      expect(user.reload.valid_password?("NewPassword123")).to be true
    end

    it "rejects an invalid token" do
      put user_password_path, params: { user: { reset_password_token: "bogus",
                                                password: "NewPassword123",
                                                password_confirmation: "NewPassword123" } }
      expect(response).not_to be_redirect
      expect(response.body).to include("Reset password token is invalid")
      expect(response.body).to include("1 error prohibited this user from being saved:")
      expect(response.body).to include('<button type="button" class="btn-close" data-bs-dismiss="alert" aria-label="Close"></button>')
      expect(user.reload.valid_password?(password)).to be true
    end
  end

  describe "unlock instructions" do
    it "renders the resend unlock instructions page" do
      get new_user_unlock_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('name="user[email]"')
    end

    it "emails unlock instructions when an account gets locked" do
      expect do
        user.lock_access!
      end.to change(ActionMailer::Base.deliveries, :size).by(1)

      expect(ActionMailer::Base.deliveries.last.body.encoded).to include("unlock_token=")
    end
  end
end
