require 'rails_helper'

RSpec.describe Channel::Telegram do
  let(:telegram_channel) { create(:channel_telegram) }

  def telegram_conversation(additional_attributes = { 'chat_id' => '123' })
    create(:conversation, inbox: telegram_channel.inbox, additional_attributes: additional_attributes)
  end

  def create_message_without_sender(**attributes)
    message = create(:message, **attributes)
    message.update!(sender: nil)
    message
  end

  describe '#convert_markdown_to_telegram_html' do
    subject { telegram_channel.send(:convert_markdown_to_telegram_html, text) }

    context 'when text contains multiple newline characters' do
      let(:text) { "Line one\nLine two\n\nLine four" }

      it 'preserves multiple newline characters' do
        expect(subject).to eq("Line one\nLine two\n\nLine four")
      end
    end

    context 'when text contains broken markdown' do
      let(:text) { 'This is a **broken markdown with <b>HTML</b> tags.' }

      it 'does not break and properly converts to Telegram HTML format and escapes html tags' do
        expect(subject).to eq('This is a **broken markdown with &lt;b&gt;HTML&lt;/b&gt; tags.')
      end
    end

    context 'when text contains markdown and HTML elements' do
      let(:text) { "Hello *world*! This is <b>bold</b> and this is <i>italic</i>.\nThis is a new line." }

      it 'converts markdown to Telegram HTML format and escapes other html' do
        expect(subject).to eq("Hello <em>world</em>! This is &lt;b&gt;bold&lt;/b&gt; and this is &lt;i&gt;italic&lt;/i&gt;.\nThis is a new line.")
      end
    end

    context 'when text contains unsupported HTML tags' do
      let(:text) { 'This is a <span>test</span> with unsupported tags.' }

      it 'removes unsupported HTML tags' do
        expect(subject).to eq('This is a &lt;span&gt;test&lt;/span&gt; with unsupported tags.')
      end
    end

    context 'when text contains special characters' do
      let(:text) { 'Special characters: & < >' }

      it 'escapes special characters' do
        expect(subject).to eq('Special characters: &amp; &lt; &gt;')
      end
    end

    context 'when text contains markdown links' do
      let(:text) { 'Check this [link](http://example.com) out!' }

      it 'converts markdown links to Telegram HTML format' do
        expect(subject).to eq('Check this <a href="http://example.com">link</a> out!')
      end
    end
  end

  describe '#chat_id' do
    it 'returns explicit chat_id from conversation additional_attributes' do
      conversation = create(:conversation, inbox: telegram_channel.inbox, additional_attributes: { 'chat_id' => '123' })
      message = create(:message, conversation: conversation)

      expect(telegram_channel.chat_id(message)).to eq('123')
    end

    it 'falls back to contact_inbox source_id when chat_id is missing' do
      contact = create(:contact, account: telegram_channel.account)
      contact_inbox = create(:contact_inbox, inbox: telegram_channel.inbox, contact: contact, source_id: '987654321')
      conversation = create(:conversation, inbox: telegram_channel.inbox, contact: contact, contact_inbox: contact_inbox,
                                           additional_attributes: {})
      message = create(:message, conversation: conversation)

      expect(telegram_channel.chat_id(message)).to eq('987654321')
    end

    it 'falls back to social_telegram_user_id when contact_inbox is unavailable' do
      contact = create(:contact, account: telegram_channel.account, additional_attributes: { social_telegram_user_id: 555 })
      conversation = create(:conversation, inbox: telegram_channel.inbox, contact: contact, additional_attributes: {})
      message = create(:message, conversation: conversation)
      allow(conversation).to receive(:contact_inbox).and_return(nil)
      allow(message).to receive(:conversation).and_return(conversation)

      expect(telegram_channel.chat_id(message)).to eq(555)
    end

    it 'does not fall back to the generic contact identifier' do
      contact = create(:contact, account: telegram_channel.account, identifier: 'telegram:123')
      conversation = create(:conversation, inbox: telegram_channel.inbox, contact: contact, additional_attributes: {})
      message = create(:message, conversation: conversation)
      allow(conversation).to receive(:contact_inbox).and_return(nil)
      allow(message).to receive(:conversation).and_return(conversation)

      expect(telegram_channel.chat_id(message)).to be_nil
    end
  end

  context 'when a valid message and empty attachments' do
    it 'send message' do
      message = create_message_without_sender(message_type: :outgoing, content: 'test', conversation: telegram_conversation)

      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")
        .with(
          body: 'chat_id=123&text=test&reply_markup=&parse_mode=HTML&reply_to_message_id='
        )
        .to_return(
          status: 200,
          body: { result: { message_id: 'telegram_123' } }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_123')
    end

    it 'prepends outgoing agent name in bold uppercase' do
      user = create(:user, name: 'Macoly Melo')
      message = create(:message, message_type: :outgoing, content: 'Oi', sender: user,
                                 conversation: create(:conversation, inbox: telegram_channel.inbox, additional_attributes: { 'chat_id' => '123' }))

      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")
        .with(
          body: "chat_id=123&text=#{ERB::Util.url_encode("<b>MACOLY MELO:</b>\nOi")}&reply_markup=&parse_mode=HTML&reply_to_message_id="
        )
        .to_return(
          status: 200,
          body: { result: { message_id: 'telegram_123' } }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_123')
    end

    it 'escapes HTML in the sender name after upcasing' do
      user = create(:user, name: 'Ana <b>&')
      message = create(:message, message_type: :outgoing, content: 'Oi', sender: user,
                                 conversation: create(:conversation, inbox: telegram_channel.inbox, additional_attributes: { 'chat_id' => '123' }))

      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")
        .with(
          body: "chat_id=123&text=#{ERB::Util.url_encode("<b>ANA &lt;B&gt;&amp;:</b>\nOi")}&reply_markup=&parse_mode=HTML&reply_to_message_id="
        )
        .to_return(
          status: 200,
          body: { result: { message_id: 'telegram_123' } }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_123')
    end

    it 'does not prepend sender name on private notes' do
      user = create(:user, name: 'Macoly Melo')
      message = create(:message, message_type: :outgoing, content: 'Oi', sender: user, private: true,
                                 conversation: create(:conversation, inbox: telegram_channel.inbox, additional_attributes: { 'chat_id' => '123' }))

      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")
        .with(
          body: 'chat_id=123&text=Oi&reply_markup=&parse_mode=HTML&reply_to_message_id='
        )
        .to_return(
          status: 200,
          body: { result: { message_id: 'telegram_123' } }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_123')
    end

    it 'send message with markdown converted to telegram HTML' do
      message = create_message_without_sender(message_type: :outgoing, content: '**test** *test* ~test~',
                                              conversation: telegram_conversation)

      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")
        .with(
          body: "chat_id=123&text=#{
            ERB::Util.url_encode('<strong>test</strong> <em>test</em> ~test~')
          }&reply_markup=&parse_mode=HTML&reply_to_message_id="
        )
        .to_return(
          status: 200,
          body: { result: { message_id: 'telegram_123' } }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_123')
    end

    it 'sends raw HTML as escaped text' do
      conversation = create(:conversation, inbox: telegram_channel.inbox, additional_attributes: { 'chat_id' => '123' })
      message = create_message_without_sender(message_type: :outgoing, content: "<a>\n<b></b></a>asdf", conversation: conversation)

      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")
        .with(
          body: "chat_id=123&text=#{
            ERB::Util.url_encode("&lt;a&gt;\n&lt;b&gt;&lt;/b&gt;&lt;/a&gt;asdf")
          }&reply_markup=&parse_mode=HTML&reply_to_message_id="
        )
        .to_return(
          status: 200,
          body: { result: { message_id: 'telegram_123' } }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_123')
    end

    it 'send message with reply_markup' do
      message = create_message_without_sender(
        message_type: :outgoing, content: 'test', content_type: 'input_select',
        content_attributes: { 'items' => [{ 'title' => 'test', 'value' => 'test' }] },
        conversation: create(:conversation, inbox: telegram_channel.inbox, additional_attributes: { 'chat_id' => '123' })
      )

      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")
        .with(
          body: 'chat_id=123&text=test' \
                '&reply_markup=%7B%22one_time_keyboard%22%3Atrue%2C%22inline_keyboard%22%3A%5B%5B%7B%22text%22%3A%22test%22%2C%22' \
                'callback_data%22%3A%22test%22%7D%5D%5D%7D&parse_mode=HTML&reply_to_message_id='
        )
        .to_return(
          status: 200,
          body: { result: { message_id: 'telegram_123' } }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_123')
    end

    it 'sends message with business_connection_id' do
      additional_attributes = { 'chat_id' => '123', 'business_connection_id' => 'eooW3KF5WB5HxTD7T826' }
      message = create_message_without_sender(message_type: :outgoing, content: 'test',
                                              conversation: telegram_conversation(additional_attributes))

      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")
        .with(
          body: 'chat_id=123&text=test&reply_markup=&parse_mode=HTML&reply_to_message_id=&business_connection_id=eooW3KF5WB5HxTD7T826'
        )
        .to_return(
          status: 200,
          body: { result: { message_id: 'telegram_123' } }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_123')
    end

    it 'send text message failed' do
      message = create_message_without_sender(message_type: :outgoing, content: 'test', conversation: telegram_conversation)

      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")
        .with(
          body: 'chat_id=123&text=test&reply_markup=&parse_mode=HTML&reply_to_message_id='
        )
        .to_return(
          status: 403,
          headers: { 'Content-Type' => 'application/json' },
          body: {
            ok: false,
            error_code: '403',
            description: 'Forbidden: bot was blocked by the user'
          }.to_json
        )
      telegram_channel.send_message_on_telegram(message)
      expect(message.reload.status).to eq('failed')
      expect(message.reload.external_error).to eq('403, Forbidden: bot was blocked by the user')
    end
  end

  context 'when message contains attachments' do
    let(:message) do
      create(:message, message_type: :outgoing, content: nil,
                       conversation: create(:conversation, inbox: telegram_channel.inbox, additional_attributes: { 'chat_id' => '123' }))
    end

    it 'calls send attachment service' do
      telegram_attachment_service = double
      attachment = message.attachments.new(account_id: message.account_id, file_type: :image)
      attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')

      allow(Telegram::SendAttachmentsService).to receive(:new).with(message: message).and_return(telegram_attachment_service)
      allow(telegram_attachment_service).to receive(:perform).and_return('telegram_456')
      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_456')
    end

    it 'prepends sender name only when media has no text' do
      user = create(:user, name: 'Macoly Melo')
      message = create(:message, message_type: :outgoing, content: '', sender: user,
                                 conversation: create(:conversation, inbox: telegram_channel.inbox, additional_attributes: { 'chat_id' => '123' }))
      attachment = message.attachments.new(account_id: message.account_id, file_type: :image)
      attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      message.save!

      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMediaGroup")
        .with do |req|
          media = JSON.parse(CGI.parse(req.body)['media'].first)
          media.first['caption'] == '<b>MACOLY MELO:</b>' && media.first['parse_mode'] == 'HTML'
        end
        .to_return(
          status: 200,
          body: { ok: true, result: [{ message_id: 'telegram_media' }] }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_media')
    end

    it 'uses outgoing text and sender name as attachment caption' do
      user = create(:user, name: 'Macoly Melo')
      message = create(:message, message_type: :outgoing, content: 'Oi', sender: user,
                                 conversation: create(:conversation, inbox: telegram_channel.inbox, additional_attributes: { 'chat_id' => '123' }))
      attachment = message.attachments.new(account_id: message.account_id, file_type: :image)
      attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      message.save!

      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMediaGroup")
        .with do |req|
          media = JSON.parse(CGI.parse(req.body)['media'].first)
          media.first['caption'] == "<b>MACOLY MELO:</b>\nOi" && media.first['parse_mode'] == 'HTML'
        end
        .to_return(
          status: 200,
          body: { ok: true, result: [{ message_id: 'telegram_media' }] }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_media')
      expect(a_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")).not_to have_been_made
    end

    it 'sends text longer than Telegram caption limit as a separate message' do
      user = create(:user, name: 'Macoly Melo')
      long_text = 'a' * 1025
      message = create(:message, message_type: :outgoing, content: long_text, sender: user,
                                 conversation: create(:conversation, inbox: telegram_channel.inbox, additional_attributes: { 'chat_id' => '123' }))
      attachment = message.attachments.new(account_id: message.account_id, file_type: :image)
      attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      message.save!

      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")
        .to_return(
          status: 200,
          body: { result: { message_id: 'telegram_123' } }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )
      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMediaGroup")
        .to_return(
          status: 200,
          body: { ok: true, result: [{ message_id: 'telegram_media' }] }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_media')
      expect(a_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")
        .with { |req| req.body.include?(ERB::Util.url_encode("<b>MACOLY MELO:</b>\n#{long_text}")) }).to have_been_made.once
      expect(a_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMediaGroup")
        .with { |req| req.body.exclude?('caption') }).to have_been_made.once
    end

    it 'keeps reply markup when input_select message has an attachment' do
      user = create(:user, name: 'Macoly Melo')
      message = create(
        :message, message_type: :outgoing, content: 'test', content_type: 'input_select', sender: user,
                  content_attributes: { 'items' => [{ 'title' => 'test', 'value' => 'test' }] },
                  conversation: create(:conversation, inbox: telegram_channel.inbox, additional_attributes: { 'chat_id' => '123' })
      )
      attachment = message.attachments.new(account_id: message.account_id, file_type: :image)
      attachment.file.attach(io: Rails.root.join('spec/assets/avatar.png').open, filename: 'avatar.png', content_type: 'image/png')
      message.save!

      reply_markup_encoded = '%7B%22one_time_keyboard%22%3Atrue%2C%22inline_keyboard%22%3A%5B%5B%7B%22text%22%3A' \
                             '%22test%22%2C%22callback_data%22%3A%22test%22%7D%5D%5D%7D'
      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")
        .with(
          body: "chat_id=123&text=#{ERB::Util.url_encode("<b>MACOLY MELO:</b>\ntest")}" \
                "&reply_markup=#{reply_markup_encoded}&parse_mode=HTML&reply_to_message_id="
        )
        .to_return(
          status: 200,
          body: { result: { message_id: 'telegram_123' } }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )
      stub_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMediaGroup")
        .with { |req| req.body.exclude?('caption') }
        .to_return(
          status: 200,
          body: { ok: true, result: [{ message_id: 'telegram_media' }] }.to_json,
          headers: { 'Content-Type' => 'application/json' }
        )

      expect(telegram_channel.send_message_on_telegram(message)).to eq('telegram_media')
      expect(a_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMessage")).to have_been_made.once
      expect(a_request(:post, "https://api.telegram.org/bot#{telegram_channel.bot_token}/sendMediaGroup")).to have_been_made.once
    end
  end
end
