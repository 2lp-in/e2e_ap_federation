
  # #33 Implement Bridgy bridging test environment (closed)                   
                                                                              
  @lumenpink created 2026-09-21 22:12                                         
                                                                              
  ### Context & Objective                                                     
                                                                              
  Provide an isolated Docker Compose environment to test POSSE (Publish on Own
  Site, Syndicate Elsewhere) and backfeed bridging via Bridgy / Bridgy Fed.   
                                                                              
  ### Requirements                                                            
                                                                              
  1. Dedicated directory and compose file (tests/federation/bridgy/docker-    
  compose.yml) running local Bridgy mock or instance.                         
  2. Verify outgoing webmentions from Indieinabox to Bridgy endpoints.        
  3. Test incoming bridged interactions (likes, reposts, comments from bridged
  networks) into Indieinabox inbox.                                           
  4. Independent execution.                                                   

